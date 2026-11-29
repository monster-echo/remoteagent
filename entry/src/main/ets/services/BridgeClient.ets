import { http, webSocket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';
import { DshAutomation, DshSession, DshWorkspace } from '../common/DshTypes';
import { DevicePlatform } from '../common/Types';
import { BridgeCrypto, EncryptedFrame } from './BridgeCrypto';
import { ParsedPairing } from './PairingService';

const DOMAIN: number = 0x0001;
const TAG: string = 'RemoteBridge';
const PROTOCOL_VERSION: number = 2;

export type BridgeState = 'idle' | 'pairing' | 'connecting' | 'online' | 'offline' | 'error';

export interface BridgeHello {
  deviceName: string;
  platform: DevicePlatform;
  dshVersion: string;
  pluginVersion: string;
  approvalMode: string;
}

export interface BridgeApproval {
  approvalId: string;
  callId: string;
  sessionId: string;
  toolName: string;
  reason: string;
  command: string;
  riskLevel: string;
  riskCategory: string;
  expiresAt: number;
}

interface BridgeOutbound {
  t: string;
  v?: number;
  role?: string;
  plugin?: string;
  ts?: number;
  workspaceId?: string;
  clientSessionId?: string;
  prompt?: string;
  sessionId?: string;
  approvalId?: string;
  decision?: string;
  automationId?: string;
  active?: boolean;
}

export interface BridgeMessage {
  role: string;
  text: string;
  ts: number;
  turn: number;
  step: number;
}

export interface BridgeStep {
  callId: string;
  name: string;
  command: string;
  status: string;
  startedAt: number;
  result: string;
  isError: boolean;
  durationMs: number;
}

export interface BridgePairResult {
  ok: boolean;
  message: string;
  deviceToken: string;
  deviceName: string;
}

export interface BridgeListener {
  onState(state: BridgeState, message: string): void;
  onHello(hello: BridgeHello): void;
  onSnapshot(hello: BridgeHello, workspaces: DshWorkspace[], sessions: DshSession[]): void;
  onSession(session: DshSession): void;
  onSessionEvent(sessionId: string, type: string, step: BridgeStep | null, text: string,
    status: string, error: string): void;
  onLatency(ms: number): void;
  onHistory(sessionId: string, steps: BridgeStep[], messages: BridgeMessage[]): void;
  onApproval(request: BridgeApproval): void;
  onApprovalCancelled(approvalId: string): void;
  onAutomations(items: DshAutomation[]): void;
  onError(message: string): void;
}

interface RawHello {
  t?: string;
  deviceName?: string;
  platform?: string;
  dshVersion?: string;
  pluginVersion?: string;
  approvalMode?: string;
}

interface RawWorkspace {
  workspaceId?: string;
  title?: string;
  path?: string;
  sessionCount?: number;
  status?: string;
}

interface RawSession {
  sessionId?: string;
  workspaceId?: string;
  title?: string;
  prompt?: string;
  status?: string;
  createdAt?: number;
  updatedAt?: number;
  stepCount?: number;
  lastText?: string;
  errorText?: string;
  cwd?: string;
}

interface RawStep {
  callId?: string;
  name?: string;
  command?: string;
  status?: string;
  startedAt?: number;
  result?: string;
  isError?: boolean;
  durationMs?: number;
}

interface RawEvent {
  type?: string;
  status?: string;
  error?: string;
  text?: string;
  step?: RawStep;
}

interface RawSessionEventMessage {
  t?: string;
  sessionId?: string;
  event?: RawEvent;
}

interface RawSessionMessage {
  t?: string;
  clientSessionId?: string;
  session?: RawSession;
}

interface RawSnapshot {
  t?: string;
  device?: RawHello;
  workspaces?: RawWorkspace[];
  sessions?: RawSession[];
  automations?: RawAutomation[];
}

interface RawApproval {
  t?: string;
  approvalId?: string;
  callId?: string;
  sessionId?: string;
  toolName?: string;
  reason?: string;
  command?: string;
  riskLevel?: string;
  riskCategory?: string;
  expiresAt?: number;
}

interface RawApprovalCancel {
  t?: string;
  approvalId?: string;
}

interface RawAutomation {
  automationId?: string;
  title?: string;
  prompt?: string;
  active?: boolean;
  nextAt?: number;
  schedule?: string;
  target?: string;
}

interface RawMessage {
  role?: string;
  text?: string;
  ts?: number;
  turn?: number;
  step?: number;
}

interface RawHistory {
  t?: string;
  sessionId?: string;
  steps?: RawStep[];
  messages?: RawMessage[];
}

interface RawAutomationSnapshot {
  t?: string;
  automations?: RawAutomation[];
}

interface RawPairResponse {
  ok?: boolean;
  message?: string;
  error?: string;
  deviceId?: string;
  deviceName?: string;
  deviceToken?: string;
  relayUrl?: string;
}

interface RawCloseResult {
  code?: number;
  reason?: string;
}

export class BridgeClient {
  private ws: webSocket.WebSocket | null = null;
  private crypto: BridgeCrypto | null = null;
  private listener: BridgeListener;
  private relayUrl: string = '';
  private deviceId: string = '';
  private token: string = '';
  private state: BridgeState = 'idle';
  private pingTimer: number = -1;
  private reconnectTimer: number = -1;
  private reconnectDelay: number = 1000;
  private manualClose: boolean = false;
  private pingSentAt: number = 0;
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

  constructor(listener: BridgeListener) {
    this.listener = listener;
  }

  getState(): BridgeState {
    return this.state;
  }

  private setState(state: BridgeState, message: string): void {
    this.state = state;
    this.listener.onState(state, message);
  }

  async pair(parsed: ParsedPairing): Promise<BridgePairResult> {
    this.setState('pairing', '正在完成配对…');
    try {
      const url = BridgeClient.httpBase(parsed.relayUrl) + '/pair/complete';
      const client = http.createHttp();
      const response = await client.request(url, {
        method: http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json' },
        extraData: JSON.stringify({ deviceId: parsed.deviceId, code: parsed.pairCode }),
        connectTimeout: 12000,
        readTimeout: 12000,
        expectDataType: http.HttpDataType.STRING
      });
      client.destroy();
      if (response.responseCode !== 200) {
        const errorText = typeof response.result === 'string' ? response.result as string : '';
        let message = '配对失败，请重新生成配对码';
        try {
          const error = JSON.parse(errorText) as RawPairResponse;
          if (error.message) message = error.message;
        } catch (_e) {
          // keep generic message
        }
        hilog.warn(DOMAIN, TAG, 'pair http %{public}d: %{public}s', response.responseCode, message);
        this.setState('error', message);
        return { ok: false, message: message, deviceToken: '', deviceName: '' };
      }
      const text = typeof response.result === 'string' ? response.result as string : '';
      const data = JSON.parse(text) as RawPairResponse;
      if (!data.deviceToken) {
        this.setState('error', '配对响应缺少设备令牌');
        return { ok: false, message: '配对响应缺少设备令牌', deviceToken: '', deviceName: '' };
      }
      return {
        ok: true,
        message: '配对成功',
        deviceToken: data.deviceToken,
        deviceName: data.deviceName ? data.deviceName : parsed.deviceName
      };
    } catch (e) {
      const message = `配对失败：${BridgeClient.errText(e)}`;
      this.setState('error', message);
      return { ok: false, message: message, deviceToken: '', deviceName: '' };
    }
  }

  async connect(relayUrl: string, deviceId: string, token: string, pairKey: string): Promise<boolean> {
    this.manualClose = false;
    this.relayUrl = relayUrl;
    this.deviceId = deviceId;
    this.token = token;
    const crypto = await BridgeCrypto.create(pairKey);
    if (crypto === null) {
      this.setState('error', '端到端密钥无效，请重新配对');
      return false;
    }
    this.crypto = crypto;
    this.open();
    return true;
  }

  private open(): void {
    if (this.manualClose) return;
    if (this.ws !== null) {
      try { this.ws.close(); } catch (_e) {}
      this.ws = null;
    }
    this.setState('connecting', '正在连接电脑…');
    const socket = webSocket.createWebSocket();
    this.ws = socket;
    socket.on('open', (_err: BusinessError, _value: Object) => {
      hilog.info(DOMAIN, TAG, 'ws open');
      this.reconnectDelay = 1000;
      this.setState('online', '已连接电脑');
      this.send({ t: 'hello', v: PROTOCOL_VERSION, role: 'controller', plugin: 'remoteagent-harmony' });
      this.startPing();
    });
    socket.on('message', (_err: BusinessError, value: string | ArrayBuffer) => {
      try {
        const text = typeof value === 'string' ? value as string : this.decoder.decodeToString(new Uint8Array(value));
        this.onText(text);
      } catch (_e) {
        // ignore malformed frame
      }
    });
    socket.on('close', (_err: BusinessError, value: webSocket.CloseResult) => {
      this.stopPing();
      this.ws = null;
      const code = value && value.code ? value.code : 0;
      hilog.warn(DOMAIN, TAG, 'ws close code=%{public}d reason=%{public}s', code, value && value.reason ? value.reason : '');
      if (this.manualClose) {
        this.setState('idle', '已断开');
        return;
      }
      if (code === 4003) {
        this.setState('error', '电脑端已解除绑定，请重新配对');
        return;
      }
      this.setState('offline', '连接已断开，正在重连…');
      this.scheduleReconnect();
    });
    socket.on('error', (_err: BusinessError) => {
      this.stopPing();
      this.ws = null;
      hilog.warn(DOMAIN, TAG, 'ws error code=%{public}d message=%{public}s', _err ? _err.code : -1,
        _err && _err.message ? _err.message : 'unknown');
      if (this.manualClose) return;
      this.setState('offline', '连接失败，正在重连…');
      this.scheduleReconnect();
    });
    const url = `${this.relayUrl}?deviceId=${encodeURIComponent(this.deviceId)}&role=controller&v=${PROTOCOL_VERSION}`;
    hilog.info(DOMAIN, TAG, 'ws connecting %{public}s tokenLen=%{public}d key=%{public}d', url, this.token.length,
      this.crypto !== null ? 1 : 0);
    socket.connect(url, { header: { Authorization: `Bearer ${this.token}` } }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'ws connect failed: %{public}s', e.message);
      this.setState('offline', '连接失败，正在重连…');
      this.scheduleReconnect();
    });
  }

  sendSessionCreate(workspaceId: string, sessionId: string, prompt: string): void {
    this.send({ t: 'session.create', workspaceId: workspaceId, clientSessionId: sessionId, prompt: prompt });
  }

  sendCancel(sessionId: string): void {
    this.send({ t: 'session.cancel', sessionId: sessionId });
  }

  sendHistory(sessionId: string): void {
    this.send({ t: 'session.history', sessionId: sessionId });
  }

  sendApproval(approvalId: string, approve: boolean): void {
    this.send({ t: 'approval.decision', approvalId: approvalId, decision: approve ? 'approve' : 'reject' });
  }

  sendAutomationRun(automationId: string): void {
    this.send({ t: 'automation.run', automationId: automationId });
  }

  sendAutomationToggle(automationId: string, active: boolean): void {
    this.send({ t: 'automation.toggle', automationId: automationId, active: active });
  }

  disconnect(): void {
    this.manualClose = true;
    this.stopPing();
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
    if (this.ws !== null) {
      try { this.ws.close({ code: 1000, reason: 'bye' }); } catch (_e) {}
      this.ws = null;
    }
    this.setState('idle', '已断开');
  }

  private scheduleReconnect(): void {
    if (this.manualClose || this.reconnectTimer >= 0) return;
    const delay = this.reconnectDelay;
    this.reconnectDelay = Math.min(30000, Math.round(this.reconnectDelay * 1.7));
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      if (!this.manualClose) this.open();
    }, delay);
  }

  private startPing(): void {
    this.stopPing();
    this.pingSentAt = Date.now();
    this.send({ t: 'ping', ts: this.pingSentAt });
    this.pingTimer = setInterval(() => {
      this.pingSentAt = Date.now();
      this.send({ t: 'ping', ts: this.pingSentAt });
    }, 20000);
  }

  private stopPing(): void {
    if (this.pingTimer >= 0) {
      clearInterval(this.pingTimer);
      this.pingTimer = -1;
    }
  }

  private send(value: BridgeOutbound): void {
    if (this.ws === null || this.crypto === null) return;
    this.crypto.encrypt(value).then((frame: EncryptedFrame | null) => {
      if (frame === null || this.ws === null) return;
      this.ws.send(JSON.stringify(frame)).catch((e: Error) => {
        hilog.warn(DOMAIN, TAG, 'send failed: %{public}s', e.message);
      });
    });
  }

  private onText(text: string): void {
    let envelope: Object;
    try {
      envelope = JSON.parse(text) as Object;
    } catch (_e) {
      return;
    }
    const head = envelope as EncryptedFrame;
    if (head.t === 'relay/ready' || head.t === 'relay/peer' || head.t === 'relay/offline') {
      this.handleControl(envelope);
      return;
    }
    if (head.t !== 'enc' || this.crypto === null) return;
    this.crypto.decrypt(head).then((plain: Object | null) => {
      if (plain === null) {
        hilog.warn(DOMAIN, TAG, 'decrypt returned null');
        return;
      }
      try { this.dispatch(plain); }
      catch (e) { hilog.warn(DOMAIN, TAG, 'dispatch failed: %{public}s', BridgeClient.errText(e)); }
    }).catch((e: Error) => {
      hilog.warn(DOMAIN, TAG, 'decrypt failed: %{public}s', e.message);
    });
  }

  private handleControl(value: Object): void {
    const msg = value as RawSnapshot;
    if (msg.t === 'relay/ready') {
      // The agent sends hello/snapshot after the room is ready.
      return;
    }
  }

  private dispatch(value: Object): void {
    const msg = value as RawSnapshot;
    hilog.info(DOMAIN, TAG, 'rx %{public}s', msg.t ? msg.t : 'unknown');
    if (msg.t === 'hello') {
      this.listener.onHello(this.helloOf(msg.device ? msg.device : msg as RawHello));
      return;
    }
    if (msg.t === 'snapshot') {
      const hello = this.helloOf(msg.device ? msg.device : {} as RawHello);
      this.listener.onSnapshot(hello, this.workspacesOf(msg.workspaces), this.sessionsOf(msg.sessions));
      return;
    }
    if (msg.t === 'session.created' || msg.t === 'session.updated') {
      const sessionMsg = value as RawSessionMessage;
      if (sessionMsg.session) {
        this.listener.onSession(this.sessionOf(sessionMsg.session, sessionMsg.clientSessionId ? sessionMsg.clientSessionId : ''));
      }
      return;
    }
    if (msg.t === 'session.event') {
      const eventMsg = value as RawSessionEventMessage;
      const event = eventMsg.event ? eventMsg.event : {} as RawEvent;
      const step = event.step ? this.stepOf(event.step) : null;
      hilog.info(DOMAIN, TAG, 'event type=%{public}s step=%{public}s', event.type ? event.type : '',
        step ? step.name : 'none');
      this.listener.onSessionEvent(eventMsg.sessionId ? eventMsg.sessionId : '',
        event.type ? event.type : '', step, event.text ? event.text : '',
        event.status ? event.status : '', event.error ? event.error : '');
      return;
    }
    if (msg.t === 'session.history') {
      const history = value as RawHistory;
      this.listener.onHistory(history.sessionId ? history.sessionId : '',
        this.stepsOf(history.steps), this.messagesOf(history.messages));
      return;
    }
    if (msg.t === 'approval.request') {
      const req = value as RawApproval;
      this.listener.onApproval({
        approvalId: req.approvalId ? req.approvalId : '',
        callId: req.callId ? req.callId : '',
        sessionId: req.sessionId ? req.sessionId : '',
        toolName: req.toolName ? req.toolName : 'tool',
        reason: req.reason ? req.reason : '需要确认',
        command: req.command ? req.command : '',
        riskLevel: req.riskLevel ? req.riskLevel : 'L3_HIGH',
        riskCategory: req.riskCategory ? req.riskCategory : 'shell_exec',
        expiresAt: req.expiresAt ? req.expiresAt : Date.now() + 180000
      });
      return;
    }
    if (msg.t === 'approval.cancelled') {
      const cancel = value as RawApprovalCancel;
      if (cancel.approvalId) this.listener.onApprovalCancelled(cancel.approvalId);
      return;
    }
    if (msg.t === 'automation.snapshot') {
      const auto = value as RawAutomationSnapshot;
      this.listener.onAutomations(this.automationsOf(auto.automations));
      return;
    }
    if (msg.t === 'pong') {
      if (this.pingSentAt > 0) {
        this.listener.onLatency(Math.max(0, Date.now() - this.pingSentAt));
      }
      return;
    }
    if (msg.t === 'error') {
      const err = value as RawPairResponse;
      const message = err.message ? err.message : (err.error ? err.error : '电脑端返回错误');
      this.listener.onError(message);
    }
  }

  private stepsOf(list: RawStep[] | undefined): BridgeStep[] {
    const out: BridgeStep[] = [];
    if (!list) return out;
    for (let i = 0; i < list.length; i++) out.push(this.stepOf(list[i]));
    return out;
  }

  private messagesOf(list: RawMessage[] | undefined): BridgeMessage[] {
    const out: BridgeMessage[] = [];
    if (!list) return out;
    for (let i = 0; i < list.length; i++) {
      const raw = list[i];
      out.push({
        role: raw.role ? raw.role : 'assistant',
        text: raw.text ? raw.text : '',
        ts: raw.ts ? raw.ts : 0,
        turn: raw.turn ? raw.turn : 0,
        step: raw.step ? raw.step : 0
      });
    }
    return out;
  }

  private stepOf(raw: RawStep): BridgeStep {
    return {
      callId: raw.callId ? raw.callId : '',
      name: raw.name ? raw.name : 'tool',
      command: raw.command ? raw.command : '',
      status: raw.status ? raw.status : 'running',
      startedAt: raw.startedAt ? raw.startedAt : 0,
      result: raw.result ? raw.result : '',
      isError: raw.isError === true,
      durationMs: raw.durationMs ? raw.durationMs : 0
    };
  }

  private helloOf(raw: RawHello): BridgeHello {
    return {
      deviceName: raw.deviceName ? raw.deviceName : '我的电脑',
      platform: BridgeClient.platformOf(raw.platform ? raw.platform : ''),
      dshVersion: raw.dshVersion ? raw.dshVersion : '',
      pluginVersion: raw.pluginVersion ? raw.pluginVersion : '',
      approvalMode: raw.approvalMode ? raw.approvalMode : 'high-risk'
    };
  }

  private workspacesOf(list: RawWorkspace[] | undefined): DshWorkspace[] {
    const out: DshWorkspace[] = [];
    if (!list) return out;
    for (let i = 0; i < list.length; i++) {
      const raw = list[i];
      const item = new DshWorkspace();
      item.workspaceId = raw.workspaceId ? raw.workspaceId : '';
      item.title = raw.title ? raw.title : '未命名工作区';
      item.path = raw.path ? raw.path : '';
      item.sessionCount = raw.sessionCount ? raw.sessionCount : 0;
      item.status = raw.status ? raw.status : 'ok';
      if (item.workspaceId.length > 0) out.push(item);
    }
    return out;
  }

  private sessionsOf(list: RawSession[] | undefined): DshSession[] {
    const out: DshSession[] = [];
    if (!list) return out;
    for (let i = 0; i < list.length; i++) {
      const item = this.sessionOf(list[i]);
      if (item.sessionId.length > 0) out.push(item);
    }
    return out;
  }

  private sessionOf(raw: RawSession, requestedSessionId: string = ''): DshSession {
    const item = new DshSession();
    item.sessionId = raw.sessionId ? raw.sessionId : '';
    item.requestedSessionId = requestedSessionId;
    item.workspaceId = raw.workspaceId ? raw.workspaceId : '';
    item.title = raw.title ? raw.title : '未命名任务';
    item.prompt = raw.prompt ? raw.prompt : '';
    item.status = raw.status ? raw.status : 'unknown';
    item.createdAt = raw.createdAt ? raw.createdAt : 0;
    item.updatedAt = raw.updatedAt ? raw.updatedAt : 0;
    item.stepCount = raw.stepCount ? raw.stepCount : 0;
    item.lastText = raw.lastText ? raw.lastText : '';
    item.errorText = raw.errorText ? raw.errorText : '';
    item.cwd = raw.cwd ? raw.cwd : '';
    return item;
  }

  private automationsOf(list: RawAutomation[] | undefined): DshAutomation[] {
    const out: DshAutomation[] = [];
    if (!list) return out;
    for (let i = 0; i < list.length; i++) {
      const raw = list[i];
      const item = new DshAutomation();
      item.automationId = raw.automationId ? raw.automationId : '';
      item.title = raw.title ? raw.title : '未命名自动化';
      item.prompt = raw.prompt ? raw.prompt : '';
      item.active = raw.active !== false;
      item.nextAt = raw.nextAt ? raw.nextAt : 0;
      item.schedule = raw.schedule ? raw.schedule : '';
      item.target = raw.target ? raw.target : '';
      if (item.automationId.length > 0) out.push(item);
    }
    return out;
  }

  private static platformOf(raw: string): DevicePlatform {
    const value = raw.toLowerCase();
    if (value.includes('harmony') || value.includes('ohos')) return 'harmony_pc';
    if (value.includes('win')) return 'windows';
    if (value.includes('linux')) return 'linux';
    return 'macos';
  }

  private static httpBase(wsUrl: string): string {
    let base = wsUrl;
    if (base.startsWith('wss://')) base = 'https://' + base.substring(6);
    else if (base.startsWith('ws://')) base = 'http://' + base.substring(5);
    return base;
  }

  private static errText(e: Object): string {
    const err = e as BusinessError;
    if (err && err.message) return err.message;
    return '网络异常';
  }
}
