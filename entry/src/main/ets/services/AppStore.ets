import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, BreakpointType } from '../common/Constants';
import { DshAutomation, DshSession, DshWorkspace } from '../common/DshTypes';
import { Formatters } from '../common/Formatters';
import { findEngine } from '../common/ModelCatalog';
import {
  AppSettings,
  AppSettingsSnapshot,
  ApprovalRiskCategory,
  AuditCategory,
  AuditRecord,
  DeviceSnapshot,
  DispatchResult,
  McpSnapshot,
  McpTool,
  ModelEngineId,
  PairedDevice,
  ProTier,
  RemoteTask,
  RiskApprovalRequest,
  RiskLevel,
  TaskArtifact,
  TaskStatus,
  TaskStep,
  ThemeMode,
  WorkflowTemplate
} from '../common/Types';
import { findWorkflow, WORKFLOW_CATALOG } from '../common/WorkflowCatalog';
import { BridgeApproval, BridgeClient, BridgeHello, BridgeListener, BridgeMessage, BridgeState, BridgeStep } from './BridgeClient';
import { CryptoVault } from './CryptoVault';
import { LiveViewService, LiveViewState } from './LiveViewService';
import { ParsedPairing, PairingService } from './PairingService';
import { RemoteDatabase } from './RemoteDatabase';
import { WidgetPublisher } from './WidgetPublisher';
import { ThemeManager } from '../common/ThemeManager';

const TAG = 'RemoteStore';

export interface PairOutcome {
  ok: boolean;
  message: string;
  device: PairedDevice | null;
  limitReached: boolean;
}

export type ApprovalListener = () => void;
export type DispatchIntentListener = (templateId: string) => void;
export type TaskRouteListener = (taskId: string) => void;

interface StepRisk {
  level: RiskLevel;
  reason: string;
}

interface ToolArguments {
  command?: string;
  description?: string;
  path?: string;
  query?: string;
}

function commandSummary(raw: string): string {
  const text = (raw || '').trim();
  if (text.length === 0) return '';
  try {
    const parsed = JSON.parse(text) as ToolArguments;
    if (parsed.command && parsed.command.length > 0) return parsed.command;
    if (parsed.path && parsed.path.length > 0) return parsed.path;
    if (parsed.query && parsed.query.length > 0) return parsed.query;
    if (parsed.description && parsed.description.length > 0) return parsed.description;
    return '';
  } catch (_e) {
    // truncated or non-JSON argument; fall back to the raw text
  }
  return text;
}

interface BackupPayload {
  app: string;
  version: number;
  exportedAt: number;
  settings: AppSettingsSnapshot;
  devices: DeviceSnapshot[];
  mcp: McpSnapshot[];
}



/**
 * 应用级唯一状态中心（@ObservedV2）：负责持久化、设备/任务/MCP/审计状态、
 * 设置联动（主题、实况窗、服务卡片）、IAP 权益与系统级唤醒回调。
 *
 * 页面只读 store，动作经过 store 的方法进入 BridgeClient；不要让页面直接改 model。
 */
@ObservedV2
export class AppStore implements BridgeListener {
  private static instance: AppStore | null = null;

  private db: RemoteDatabase = new RemoteDatabase();
  private context: common.UIAbilityContext | null = null;
  private bridgeInstance: BridgeClient | null = null;
  private auditQueue: Promise<void> = Promise.resolve();
  private initFailed: boolean = false;
  private approvalListener: ApprovalListener | null = null;
  private dispatchListener: DispatchIntentListener | null = null;
  private routeListener: TaskRouteListener | null = null;
  private pendingDispatchTemplate: string = '';
  private pendingRouteTaskId: string = '';

  @Trace initialized: boolean = false;
  @Trace privacyAccepted: boolean = false;
  @Trace settings: AppSettings = new AppSettings();
  @Trace devices: PairedDevice[] = [];
  @Trace currentDeviceId: string = '';
  @Trace mcpTools: McpTool[] = [];
  @Trace workspaces: DshWorkspace[] = [];
  @Trace sessions: DshSession[] = [];
  @Trace automations: DshAutomation[] = [];
  @Trace currentWorkspaceId: string = '';
  @Trace bridgeState: BridgeState = 'idle';
  @Trace bridgeMessage: string = '';
  @Trace bridgeLatency: number = 0;
  @Trace bridgeHello: BridgeHello = {
    deviceName: '',
    platform: 'macos',
    dshVersion: '',
    pluginVersion: '',
    approvalMode: 'high-risk'
  };
  @Trace task: RemoteTask | null = null;
  @Trace history: RemoteTask[] = [];
  @Trace auditLogs: AuditRecord[] = [];
  @Trace currentBreakpoint: BreakpointType = 'sm';
  @Trace isLandscape: boolean = false;
  @Trace windowWidthVp: number = 360;
  @Trace windowHeightVp: number = 780;

  static getInstance(): AppStore {
    if (AppStore.instance === null) {
      AppStore.instance = new AppStore();
    }
    return AppStore.instance;
  }

  private bridge(): BridgeClient {
    if (this.bridgeInstance === null) {
      this.bridgeInstance = new BridgeClient(this);
    }
    return this.bridgeInstance;
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.initialized && !this.initFailed) {
      this.context = context;
      return;
    }
    this.context = context;
    this.initFailed = false;
    try {
      await this.db.init(context);
      this.settings = await this.db.loadSettings();
      this.privacyAccepted = this.settings.privacyAccepted;
      this.devices = await this.db.loadDevices();
      this.mcpTools = await this.db.loadMcp();
      if (this.mcpTools.length === 0) {
        this.mcpTools = AppStore.defaultMcpTools();
        await this.db.saveMcp(this.mcpTools);
      }
      this.history = await this.db.loadTasks(AppConstants.MAX_HISTORY);
      this.auditLogs = await this.db.loadAudits(AppConstants.MAX_AUDIT);
      this.sanitizeHistory();
      this.refreshEntitlement();
      this.currentDeviceId = this.pickDefaultDeviceId();
      this.purgeDemoData();
      this.initialized = true;
      this.initFailed = false;
      this.publishWidget();
      hilog.info(0x0001, TAG, 'init done devices=%{public}d history=%{public}d',
        this.devices.length, this.history.length);
    } catch (e) {
      // 允许下次 init 重试；同时结束 splash，避免界面永远卡在启动态
      this.initFailed = true;
      this.initialized = true;
      hilog.error(0x0001, TAG, 'init failed: %{public}s', e instanceof Error ? e.message : String(e));
    }
    if (this.privacyAccepted) this.connectBridge();
  }

  async acceptPrivacyPolicy(): Promise<void> {
    this.privacyAccepted = true;
    this.settings.privacyAccepted = true;
    this.currentDeviceId = this.pickDefaultDeviceId();
    await this.db.saveSettings(this.settings);
    this.publishWidget();
    if (this.currentDevice() !== null) this.connectBridge();
  }

  /** Removes pre-1.0 demo devices/tasks when a real app starts. */
  private purgeDemoData(): void {
    let dirty = false;
    const realDevices: PairedDevice[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const legacy = this.devices[i].bridgeTokenCipher.length === 0;
      if (this.devices[i].isDemo || legacy) dirty = true;
      else realDevices.push(this.devices[i]);
    }
    if (dirty) {
      this.devices = realDevices;
      if (this.currentDeviceId.length > 0 && this.findDevice(this.currentDeviceId) === null) {
        this.currentDeviceId = this.pickDefaultDeviceId();
      }
      this.db.saveDevices(this.devices).catch(() => {});
    }
    const cleanHistory: RemoteTask[] = [];
    for (let i = 0; i < this.history.length; i++) {
      if (this.history[i].isDemo || this.findDevice(this.history[i].deviceId) === null) {
        this.db.deleteTask(this.history[i].taskId).catch(() => {});
        dirty = true;
      } else {
        cleanHistory.push(this.history[i]);
      }
    }
    if (dirty) this.history = cleanHistory;
  }

  // ------------------------------------------------------------ listeners

  registerApprovalListener(listener: ApprovalListener): void {
    this.approvalListener = listener;
    if (this.task !== null && this.task.status === 'awaiting_risk_approval') {
      listener();
    }
  }

  clearApprovalListener(): void {
    this.approvalListener = null;
  }

  registerDispatchListener(listener: DispatchIntentListener): void {
    this.dispatchListener = listener;
    if (this.pendingDispatchTemplate) {
      const template = this.pendingDispatchTemplate;
      this.pendingDispatchTemplate = '';
      listener(template);
    }
  }

  clearDispatchListener(): void {
    this.dispatchListener = null;
  }

  registerRouteListener(listener: TaskRouteListener): void {
    this.routeListener = listener;
    if (this.pendingRouteTaskId) {
      const id = this.pendingRouteTaskId;
      this.pendingRouteTaskId = '';
      listener(id);
    }
  }

  clearRouteListener(): void {
    this.routeListener = null;
  }

  requestWidgetDispatch(templateId: string): void {
    if (this.dispatchListener !== null) {
      this.dispatchListener(templateId);
    } else {
      this.pendingDispatchTemplate = templateId;
    }
  }

  requestLiveViewRoute(taskId: string): void {
    if (this.routeListener !== null) {
      this.routeListener(taskId);
    } else {
      this.pendingRouteTaskId = taskId;
    }
  }

  private notifyApproval(): void {
    if (this.approvalListener !== null) {
      this.approvalListener();
    }
  }

  // ------------------------------------------------------------ dispatch

  /** Picks a DSH workspace for the next task. */
  selectWorkspace(workspaceId: string): void {
    for (let i = 0; i < this.workspaces.length; i++) {
      if (this.workspaces[i].workspaceId === workspaceId) {
        this.currentWorkspaceId = workspaceId;
        return;
      }
    }
  }

  currentWorkspace(): DshWorkspace | null {
    for (let i = 0; i < this.workspaces.length; i++) {
      if (this.workspaces[i].workspaceId === this.currentWorkspaceId) return this.workspaces[i];
    }
    return this.workspaces.length > 0 ? this.workspaces[0] : null;
  }

  dispatchPrompt(prompt: string): DispatchResult {
    return this.dispatchInternal('', prompt);
  }

  dispatchTemplate(templateId: string): DispatchResult {
    const template = findWorkflow(templateId);
    const prompt = template !== null ? template.promptHint : '';
    return this.dispatchInternal(templateId, prompt);
  }

  dispatchWith(templateId: string, prompt: string): DispatchResult {
    return this.dispatchInternal(templateId, prompt);
  }

  private dispatchInternal(templateId: string, prompt: string): DispatchResult {
    const device = this.currentDevice();
    if (device === null) {
      return { ok: false, message: '请先配对一台运行 DeepSeek Harness 的电脑', quotaExceeded: false, task: null };
    }
    if (this.bridgeState !== 'online') {
      return { ok: false, message: '电脑尚未连接，请检查中继或重新配对', quotaExceeded: false, task: null };
    }
    if (this.task !== null && this.task.isLive()) {
      return { ok: false, message: '当前任务尚未结束，可先急停或等待完成', quotaExceeded: false, task: null };
    }
    const workspace = this.currentWorkspace();
    if (workspace === null) {
      return { ok: false, message: '电脑端还没有工作区，请先在 DeepSeek Harness 打开一个项目', quotaExceeded: false, task: null };
    }
    const text = prompt.trim();
    if (text.length === 0) {
      return { ok: false, message: '请输入要交给电脑的任务', quotaExceeded: false, task: null };
    }
    const sessionId = util.generateRandomUUID();
    const task = RemoteTask.create(device, Formatters.truncate(text, 32), text, 'dsh');
    task.taskId = sessionId;
    task.status = 'running';
    task.progress = 8;
    task.addLog('info', `已连接 ${device.deviceName} · ${workspace.title}`);
    task.addLog('muted', `$ dsh run "${Formatters.truncate(text, 64)}"`);
    this.task = task;
    this.db.saveTask(task).catch(() => {});
    this.syncLiveView(task);
    this.publishWidget();
    this.addAudit('execute', '创建 DSH 远程会话', `${workspace.title} · ${Formatters.truncate(text, 48)}`, 'L1_LOW');
    this.bridge().sendSessionCreate(workspace.workspaceId, sessionId, text);
    return { ok: true, message: '已发送给电脑端 DSH', quotaExceeded: false, task: task };
  }

  confirmPlan(taskId: string): boolean {
    return false;
  }

  cancelPlan(): void {
    this.abortTask();
  }

  approveApproval(approvalId: string): boolean {
    if (this.task === null || this.task.approval === null || this.task.approval.approvalId !== approvalId) return false;
    if (this.task.approval.isExpired()) {
      this.task.approval.status = 'expired';
      this.task.status = 'running';
      return false;
    }
    this.task.approval.status = 'approved';
    this.task.status = 'running';
    this.task.addLog('ok', '手机端已批准高危操作，电脑端继续执行');
    this.bridge().sendApproval(approvalId, true);
    this.persistCurrent();
    return true;
  }

  skipApproval(approvalId: string): boolean {
    if (this.task === null || this.task.approval === null || this.task.approval.approvalId !== approvalId) return false;
    this.task.approval.status = 'rejected';
    this.task.status = 'running';
    const step = this.findStep(this.task, this.task.approval.stepId);
    if (step !== null) {
      step.status = 'skipped';
      step.logLevel = 'warn';
      step.summary = '用户拒绝该高危操作';
    }
    this.task.addLog('warn', '手机端拒绝高危操作，DSH 将按失败结果继续');
    this.bridge().sendApproval(approvalId, false);
    this.persistCurrent();
    return true;
  }

  checkApprovalExpiry(): boolean {
    if (this.task === null || this.task.approval === null) return false;
    if (!this.task.approval.isExpired()) return false;
    this.task.approval.status = 'expired';
    this.task.status = 'running';
    this.task.addLog('warn', '审批已超时，电脑端将按拒绝处理');
    this.bridge().sendApproval(this.task.approval.approvalId, false);
    this.persistCurrent();
    return true;
  }

  abortTask(): boolean {
    if (this.task === null || !this.task.isLive()) return false;
    this.bridge().sendCancel(this.task.taskId);
    this.task.status = 'stopped';
    this.task.progress = 100;
    this.task.errorText = '用户急停';
    this.task.addLog('danger', '已发送急停指令，电脑端会话被取消');
    this.finishTask(this.task);
    return true;
  }

  clearCurrentTask(): void {
    if (this.task !== null && this.task.isLive()) this.abortTask();
    this.task = null;
    LiveViewService.stopAll().catch(() => {});
    this.publishWidget();
  }

  engineReset(): void {
    // Kept for compatibility with the old UI; the bridge reconnects on demand.
  }

  findTask(taskId: string): RemoteTask | null {
    if (this.task !== null && this.task.taskId === taskId) return this.task;
    for (let i = 0; i < this.history.length; i++) {
      if (this.history[i].taskId === taskId) return this.history[i];
    }
    for (let i = 0; i < this.sessions.length; i++) {
      if (this.sessions[i].sessionId === taskId) {
        const task = this.taskFromSession(this.sessions[i]);
        this.requestHistory(taskId);
        return task;
      }
    }
    return null;
  }

  requestHistory(taskId: string): void {
    if (this.bridgeState === 'online') this.bridge().sendHistory(taskId);
  }

  private findStep(task: RemoteTask, stepId: string): TaskStep | null {
    for (let i = 0; i < task.steps.length; i++) {
      if (task.steps[i].stepId === stepId) return task.steps[i];
    }
    return null;
  }

  deleteHistoryTask(taskId: string): void {
    this.db.deleteTask(taskId).catch(() => {});
    const next: RemoteTask[] = [];
    for (let i = 0; i < this.history.length; i++) {
      if (this.history[i].taskId !== taskId) next.push(this.history[i]);
    }
    this.history = next;
  }

  // ------------------------------------------------------------ devices

  currentDevice(): PairedDevice | null {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].deviceId === this.currentDeviceId) return this.devices[i];
    }
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].isOnline()) return this.devices[i];
    }
    return this.devices.length > 0 ? this.devices[0] : null;
  }

  switchDevice(deviceId: string): void {
    const found = this.findDevice(deviceId);
    if (found === null) return;
    this.currentDeviceId = deviceId;
    this.settings.defaultDeviceId = deviceId;
    this.saveSettingsSoon();
    this.publishWidget();
    if (this.bridgeInstance !== null) this.bridgeInstance.disconnect();
    this.bridgeInstance = null;
    this.workspaces = [];
    this.sessions = [];
    this.connectBridge();
  }

  findDevice(deviceId: string): PairedDevice | null {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].deviceId === deviceId) return this.devices[i];
    }
    return null;
  }

  deviceLimit(): number {
    return this.isPro ? AppConstants.PRO_DEVICE_LIMIT : AppConstants.FREE_DEVICE_LIMIT;
  }

  async pairWithLink(raw: string): Promise<PairOutcome> {
    const parsed = PairingService.parse(raw);
    if (!parsed.valid) {
      return { ok: false, message: parsed.message, device: null, limitReached: false };
    }
    let realCount = 0;
    let existing: PairedDevice | null = null;
    for (let i = 0; i < this.devices.length; i++) {
      if (!this.devices[i].isDemo) realCount += 1;
      if (this.devices[i].deviceId === parsed.deviceId) existing = this.devices[i];
    }
    if (existing === null && realCount >= this.deviceLimit()) {
      return {
        ok: false,
        message: this.isPro ? `Pro 版最多绑定 ${AppConstants.PRO_DEVICE_LIMIT} 台电脑，可先吊销不用的设备` :
          `免费版最多绑定 ${AppConstants.FREE_DEVICE_LIMIT} 台电脑，升级 Pro 可绑定 ${AppConstants.PRO_DEVICE_LIMIT} 台`,
        device: null,
        limitReached: true
      };
    }
    const client = this.bridge();
    const result = await client.pair(parsed);
    if (!result.ok) {
      hilog.warn(0x0001, TAG, 'pair failed: %{public}s', result.message);
      return { ok: false, message: result.message, device: null, limitReached: false };
    }
    const tokenCipher = await CryptoVault.encrypt(result.deviceToken);
    const keyCipher = await CryptoVault.encrypt(parsed.pairKey);
    if (tokenCipher.length === 0 || keyCipher.length === 0) {
      hilog.error(0x0001, TAG, 'HUKS credential write failed token=%{public}d key=%{public}d',
        tokenCipher.length, keyCipher.length);
      return { ok: false, message: '本机安全存储不可用，无法保存配对凭证', device: null, limitReached: false };
    }
    const device = new PairedDevice();
    device.deviceId = parsed.deviceId;
    device.deviceName = result.deviceName.length > 0 ? result.deviceName : parsed.deviceName;
    device.platform = parsed.platform;
    device.agentVersion = '1.0.0';
    device.pluginVersion = '1.0.0';
    device.bridgeTokenCipher = tokenCipher;
    device.pairKeyCipher = keyCipher;
    device.relayUrl = parsed.relayUrl;
    device.connectionMode = 'cloud_relay';
    device.rttMs = 0;
    device.sandboxDirs = [];
    device.pairedAt = Date.now();
    device.lastSeenAt = Date.now();
    device.isDemo = false;
    device.publicKeyFingerprint = (await CryptoVault.sha256Hex(parsed.deviceId + result.deviceToken)).substring(0, 32);
    const next: PairedDevice[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      if (!this.devices[i].isDemo && this.devices[i].deviceId !== device.deviceId) next.push(this.devices[i]);
    }
    device.isDefault = next.length === 0;
    next.push(device);
    for (let i = 0; i < next.length; i++) next[i].isDefault = next[i].deviceId === device.deviceId;
    this.devices = next;
    this.currentDeviceId = device.deviceId;
    this.settings.defaultDeviceId = device.deviceId;
    await this.db.saveDevices(this.devices);
    await this.db.saveSettings(this.settings);
    this.addAudit('pair', '完成电脑端配对', `${device.deviceName} · ${parsed.platform}`, 'L1_LOW');
    this.publishWidget();
    // Use the in-memory token/key for the first connection; the HUKS-encrypted
    // copies are used on the next app launch.
    hilog.info(0x0001, TAG, 'pair ok tokenLen=%{public}d keyLen=%{public}d',
      result.deviceToken.length, parsed.pairKey.length);
    this.bridge().connect(parsed.relayUrl, parsed.deviceId, result.deviceToken, parsed.pairKey);
    return { ok: true, message: `已配对 ${device.deviceName}`, device: device, limitReached: false };
  }

  async connectBridge(): Promise<void> {
    const device = this.currentDevice();
    if (device === null || device.bridgeTokenCipher.length === 0 || device.pairKeyCipher.length === 0 ||
      device.relayUrl.length === 0) {
      this.bridgeState = 'idle';
      this.bridgeMessage = device === null ? '未配对电脑' : '配对凭证缺失，请重新配对';
      return;
    }
    const token = await CryptoVault.decrypt(device.bridgeTokenCipher);
    const key = await CryptoVault.decrypt(device.pairKeyCipher);
    if (token.length === 0 || key.length === 0) {
      this.bridgeState = 'error';
      this.bridgeMessage = '无法解密配对凭证，请重新配对';
      return;
    }
    this.bridgeState = 'connecting';
    this.bridgeMessage = '正在连接电脑…';
    await this.bridge().connect(device.relayUrl, device.deviceId, token, key);
  }

  disconnectBridge(): void {
    if (this.bridgeInstance !== null) this.bridgeInstance.disconnect();
    this.bridgeState = 'idle';
  }

  revokeDevice(deviceId: string): void {
    const device = this.findDevice(deviceId);
    if (device === null) return;
    if (this.task !== null && this.task.deviceId === deviceId && this.task.isLive()) {
      this.abortTask();
    }
    if (this.currentDeviceId === deviceId) this.disconnectBridge();
    const next: PairedDevice[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].deviceId !== deviceId) next.push(this.devices[i]);
    }
    this.devices = next;
    if (this.currentDeviceId === deviceId) {
      this.currentDeviceId = next.length > 0 ? next[0].deviceId : '';
      this.settings.defaultDeviceId = this.currentDeviceId;
      this.saveSettingsSoon();
    }
    this.db.saveDevices(this.devices).catch(() => {});
    this.addAudit('pair', '移除已配对电脑', `${device.deviceName} · ${Formatters.shortHash(device.publicKeyFingerprint)}`,
      'L2_MEDIUM');
    this.publishWidget();
  }

  private pickDefaultDeviceId(): string {
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].deviceId === this.settings.defaultDeviceId) return this.devices[i].deviceId;
    }
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].isOnline()) {
        this.settings.defaultDeviceId = this.devices[i].deviceId;
        return this.devices[i].deviceId;
      }
    }
    return this.devices.length > 0 ? this.devices[0].deviceId : '';
  }

  // ------------------------------------------------------------ settings

  get isPro(): boolean {
    if (this.settings.proTier === 'free') return false;
    return this.settings.proExpireAt === 0 || this.settings.proExpireAt > Date.now();
  }

  proLabel(): string {
    return this.isPro ? 'Pro 已激活' : '免费版';
  }

  modelLabel(): string {
    return findEngine(this.settings.modelEngine).name;
  }

  modelKeyConfigured(): boolean {
    return this.settings.modelApiKeyCipher.length > 0;
  }

  setThemeMode(mode: ThemeMode): void {
    this.settings.themeMode = mode;
    ThemeManager.applyMode(mode);
    this.saveSettingsSoon();
  }

  setLiveViewEnabled(enabled: boolean): void {
    this.settings.liveViewEnabled = enabled;
    this.saveSettingsSoon();
    if (!enabled) {
      LiveViewService.stopAll().catch(() => {});
    } else if (this.task !== null) {
      this.syncLiveView(this.task);
    }
    this.addAudit('settings', enabled ? '开启实况窗通知' : '关闭实况窗通知', '', 'L1_LOW');
  }

  setBioAuthRequired(required: boolean): void {
    this.settings.bioAuthRequired = required;
    this.saveSettingsSoon();
    this.addAudit('settings', required ? '开启高危强制生物验证' : '关闭高危强制生物验证', '', 'L2_MEDIUM');
  }

  setAutoApproveLowRisk(enabled: boolean): void {
    this.settings.autoApproveLowRisk = enabled;
    this.saveSettingsSoon();
    this.addAudit('settings', enabled ? '低风险任务免确认' : '所有任务需确认计划', '', 'L1_LOW');
  }

  setMcpEnabled(id: string, enabled: boolean): void {
    for (let i = 0; i < this.mcpTools.length; i++) {
      if (this.mcpTools[i].id === id) {
        this.mcpTools[i].enabled = enabled;
        this.addAudit('mcp', enabled ? '启用 MCP 工具' : '停用 MCP 工具',
          `${this.mcpTools[i].name} · ${this.mcpTools[i].permission}`, 'L1_LOW');
      }
    }
    this.db.saveMcp(this.mcpTools).catch(() => {});
    this.publishWidget();
  }

  async saveModelConfig(engineId: string, baseUrl: string, modelId: string, apiKey: string): Promise<void> {
    const option = findEngine(engineId as ModelEngineId);
    const changedEngine = this.settings.modelEngine !== option.id;
    // 先完成加密再改设置：HUKS 失败时不能留下“引擎已切换但密钥未保存”的半状态
    let cipher = '';
    if (apiKey.length > 0) {
      cipher = await CryptoVault.encrypt(apiKey);
      if (!cipher) {
        throw new Error('HUKS_ENCRYPT_FAILED');
      }
    }
    this.settings.modelEngine = option.id;
    this.settings.modelProviderMode = option.providerMode;
    this.settings.modelBaseUrl = baseUrl;
    this.settings.modelId = modelId;
    if (cipher.length > 0) {
      this.settings.modelApiKeyCipher = cipher;
    } else if (changedEngine) {
      this.settings.modelApiKeyCipher = '';
    }
    await this.db.saveSettings(this.settings);
    this.addAudit('settings', '切换模型引擎', `${option.name} · ${modelId}`, 'L1_LOW');
  }

  async clearModelKey(): Promise<void> {
    this.settings.modelApiKeyCipher = '';
    await this.db.saveSettings(this.settings);
    this.addAudit('security', '清除 BYOK 密钥', this.modelLabel(), 'L2_MEDIUM');
  }

  applyProTier(tier: ProTier, expireAt: number = 0): void {
    this.settings.proTier = tier;
    const now = Date.now();
    if (tier === 'free') {
      this.settings.proExpireAt = 0;
    } else if (expireAt > now) {
      // 优先使用 IAP 返回的真实到期时间，避免恢复购买时把过期订阅续期
      this.settings.proExpireAt = expireAt;
    } else if (tier === 'pro_monthly') {
      this.settings.proExpireAt = now + 31 * 24 * 3600 * 1000;
    } else {
      this.settings.proExpireAt = now + 366 * 24 * 3600 * 1000;
    }
    this.saveSettingsSoon();
    this.addAudit('pro', tier === 'free' ? '会员权益失效' : 'Pro 会员已激活',
      tier === 'pro_monthly' ? '月度订阅' : (tier === 'pro_yearly' ? '年度订阅' : '免费版'), 'L1_LOW');
    this.publishWidget();
  }

  private refreshEntitlement(): void {
    if (this.settings.proTier !== 'free' && this.settings.proExpireAt > 0 &&
      this.settings.proExpireAt <= Date.now()) {
      this.settings.proTier = 'free';
      this.settings.proExpireAt = 0;
      this.saveSettingsSoon();
    }
  }

  private saveSettingsSoon(): void {
    this.db.saveSettings(this.settings).catch(() => {});
  }

  // ------------------------------------------------------------ live view / widget

  private syncLiveView(task: RemoteTask): void {
    const step = task.activeStep();
    const state: LiveViewState = {
      taskId: task.taskId,
      title: task.title,
      status: task.status,
      progress: task.progress,
      stepTitle: step !== null ? step.title : task.title,
      deviceName: task.deviceName
    };
    LiveViewService.sync(this.settings.liveViewEnabled, state).catch(() => {});
  }

  publishWidget(): void {
    const dev = this.currentDevice();
    const snap = WidgetPublisher.emptySnapshot();
    if (dev !== null) {
      snap.deviceName = dev.deviceName;
      snap.deviceStatus = dev.isOnline() ? `${dev.modeLabel()} · ${Formatters.rtt(dev.rttMs)}` : '离线';
    } else {
      snap.deviceName = '未配对电脑';
      snap.deviceStatus = '离线';
    }
    if (this.task !== null) {
      snap.taskTitle = this.task.title;
      snap.progress = this.task.progress;
      snap.statusText = this.task.statusLabel();
    } else {
      snap.taskTitle = '暂无进行中的任务';
      snap.statusText = '空闲就绪';
    }
    snap.quick1 = '清理下载';
    snap.quick2 = '汇总邮件';
    snap.quick3 = '构建巡检';
    snap.updatedAt = Date.now();
    if (this.context !== null) {
      WidgetPublisher.push(this.context, snap).catch(() => {});
    }
  }

  // ------------------------------------------------------------ artifacts

  async buildBackup(): Promise<string> {
    const deviceSnaps: DeviceSnapshot[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      deviceSnaps.push(this.devices[i].toSnapshot());
    }
    const mcpSnaps: McpSnapshot[] = [];
    for (let i = 0; i < this.mcpTools.length; i++) {
      mcpSnaps.push(this.mcpTools[i].toSnapshot());
    }
    const payload: BackupPayload = {
      app: AppConstants.BUNDLE_NAME,
      version: 1,
      exportedAt: Date.now(),
      settings: this.settings.toSnapshot(),
      devices: deviceSnaps,
      mcp: mcpSnaps
    };
    const cipher = await CryptoVault.encrypt(JSON.stringify(payload));
    if (!cipher) {
      throw new Error('HUKS_ENCRYPT_FAILED');
    }
    this.settings.lastBackupAt = Date.now();
    await this.db.saveSettings(this.settings);
    this.addAudit('security', '导出加密配置备份', '配置 + 设备令牌 + MCP 开关（HUKS 加密）', 'L2_MEDIUM');
    return cipher;
  }

  backupFileName(): string {
    const d = new Date();
    return `remoteagent_backup_${d.getFullYear()}${Formatters.two(d.getMonth() + 1)}${Formatters.two(d.getDate())}.rabak`;
  }

  // ------------------------------------------------------------ audit

  addAudit(category: AuditCategory, title: string, detail: string, risk: RiskLevel): void {
    this.auditQueue = this.auditQueue
      .then(() => this.appendAudit(category, title, detail, risk, Date.now()))
      .catch((e: Error) => {
        hilog.warn(0x0001, TAG, 'audit queue failed: %{public}s', e.message);
      });
  }

  private async appendAudit(category: AuditCategory, title: string, detail: string, risk: RiskLevel,
    ts: number): Promise<void> {
    const prev = this.auditLogs.length > 0 ? this.auditLogs[0].hash : 'GENESIS';
    const device = this.currentDevice();
    const deviceName = device !== null ? device.deviceName : '本机';
    const hash = await CryptoVault.sha256Hex(`${prev}|${ts}|${category}|${title}|${detail}|${deviceName}`);
    const record = AuditRecord.create(category, title, detail, risk, deviceName, hash, prev);
    record.ts = ts;
    const next: AuditRecord[] = [record];
    for (let i = 0; i < this.auditLogs.length && next.length < AppConstants.MAX_AUDIT; i++) {
      next.push(this.auditLogs[i]);
    }
    this.auditLogs = next;
    await this.db.addAudit(record);
  }

  async clearAudits(): Promise<void> {
    await this.auditQueue;
    await this.db.clearAudits();
    this.auditLogs = [];
    this.addAudit('security', '清空审计日志', '本地滚动审计记录已清空', 'L2_MEDIUM');
  }

  verifyAuditChain(): boolean {
    if (this.auditLogs.length <= 1) return true;
    for (let i = 0; i < this.auditLogs.length - 1; i++) {
      if (this.auditLogs[i].prevHash !== this.auditLogs[i + 1].hash) return false;
    }
    return true;
  }

  /** 逐条重算 SHA-256，检测 RDB 内容被篡改（仅校验指针连续性不够）。 */
  async verifyAuditChainAsync(): Promise<boolean> {
    let prev = 'GENESIS';
    for (let i = this.auditLogs.length - 1; i >= 0; i--) {
      const record = this.auditLogs[i];
      if (record.prevHash !== prev) return false;
      const expected = await CryptoVault.sha256Hex(
        `${prev}|${record.ts}|${record.category}|${record.title}|${record.detail}|${record.deviceName}`);
      if (expected !== record.hash) return false;
      prev = record.hash;
    }
    return true;
  }

  // ------------------------------------------------------------ wipe / restore

  private clearArtifactCache(): void {
    if (this.context === null) return;
    const dir = `${this.context.cacheDir}/artifacts`;
    try {
      const names = fs.listFileSync(dir);
      for (let i = 0; i < names.length; i++) {
        try {
          fs.unlinkSync(`${dir}/${names[i]}`);
        } catch (_e) {
          // 单文件删除失败不阻塞整体抹除
        }
      }
      fs.rmdirSync(dir);
    } catch (_e) {
      // 目录不存在时忽略
    }
  }

  async wipeAll(): Promise<void> {
    this.engineReset();
    await this.auditQueue;
    this.task = null;
    this.history = [];
    this.auditLogs = [];
    this.devices = [];
    this.currentDeviceId = '';
    this.mcpTools = AppStore.defaultMcpTools();
    this.clearArtifactCache();
    await this.db.clearAll();
    await CryptoVault.deleteKey();
    await LiveViewService.stopAll();
    this.settings = new AppSettings();
    // 保留迁移标记：抹除后不再触发旧版演示数据回灌
    this.settings.demoSeeded = true;
    this.settings.privacyAccepted = false;
    this.privacyAccepted = false;
    await this.db.saveSettings(this.settings);
    ThemeManager.applyMode('system');
    if (this.context !== null) {
      WidgetPublisher.push(this.context, WidgetPublisher.emptySnapshot()).catch(() => {});
    }
  }

  private upsertHistory(task: RemoteTask): void {
    const next: RemoteTask[] = [task];
    for (let i = 0; i < this.history.length; i++) {
      if (this.history[i].taskId !== task.taskId) next.push(this.history[i]);
    }
    if (next.length > AppConstants.MAX_HISTORY) {
      next.splice(AppConstants.MAX_HISTORY, next.length - AppConstants.MAX_HISTORY);
    }
    this.history = next;
  }

  private sanitizeHistory(): void {
    for (let i = 0; i < this.history.length; i++) {
      const t = this.history[i];
      if (t.isLive()) {
        t.status = 'failed';
        t.errorText = 'APP_RESTARTED';
        if (t.approval !== null && t.approval.status === 'pending') t.approval.status = 'expired';
        for (let j = 0; j < t.steps.length; j++) {
          if (t.steps[j].status === 'running' || t.steps[j].status === 'awaiting_approval') {
            t.steps[j].status = 'cancelled';
          }
        }
        t.addLog('danger', '应用重启，上一笔远程任务已中断（执行记录已保留）');
        this.db.saveTask(t).catch(() => {});
      }
    }
  }

  // ------------------------------------------------------------ bridge events

  onState(state: BridgeState, message: string): void {
    this.bridgeState = state;
    this.bridgeMessage = message;
    hilog.info(0x0001, TAG, 'bridge state %{public}s: %{public}s', state, message);
    const device = this.currentDevice();
    if (device !== null) {
      if (state === 'online') {
        device.connectionMode = 'cloud_relay';
        device.lastSeenAt = Date.now();
      } else if (state === 'offline' || state === 'error' || state === 'idle') {
        device.connectionMode = 'offline';
      }
    }
    this.publishWidget();
  }

  onHello(hello: BridgeHello): void {
    this.bridgeHello = hello;
    const device = this.currentDevice();
    if (device !== null) {
      device.deviceName = hello.deviceName.length > 0 ? hello.deviceName : device.deviceName;
      device.platform = hello.platform;
      device.dshVersion = hello.dshVersion;
      device.pluginVersion = hello.pluginVersion;
      device.agentVersion = hello.pluginVersion;
      device.lastSeenAt = Date.now();
      this.db.saveDevices(this.devices).catch(() => {});
    }
  }

  onSnapshot(hello: BridgeHello, workspaces: DshWorkspace[], sessions: DshSession[]): void {
    this.onHello(hello);
    this.workspaces = workspaces;
    this.sessions = sessions;
    let found = false;
    for (let i = 0; i < workspaces.length; i++) {
      if (workspaces[i].workspaceId === this.currentWorkspaceId) found = true;
    }
    if (!found) this.currentWorkspaceId = workspaces.length > 0 ? workspaces[0].workspaceId : '';
    this.syncHistoryFromSessions();
    if (this.task === null) {
      for (let i = 0; i < sessions.length; i++) {
        if (sessions[i].isLive()) {
          this.task = this.taskFromSession(sessions[i]);
          this.syncLiveView(this.task);
          this.requestHistory(sessions[i].sessionId);
          break;
        }
      }
    }
    this.publishWidget();
  }

  onSession(session: DshSession): void {
    hilog.info(0x0001, TAG, 'session event %{public}s requested=%{public}s status=%{public}s',
      session.sessionId, session.requestedSessionId, session.status);
    this.upsertSession(session);
    if (this.task !== null && session.requestedSessionId.length > 0 &&
      this.task.taskId === session.requestedSessionId && this.task.taskId !== session.sessionId) {
      // DSH normalizes new session ids (e.g. prefixes "session-"). Re-key the
      // in-flight local task so subsequent events land on it.
      const previous = this.task.taskId;
      this.task.taskId = session.sessionId;
      this.db.deleteTask(previous).catch(() => {});
      this.db.saveTask(this.task).catch(() => {});
    }
    if (this.task !== null && this.task.taskId === session.sessionId) {
      this.task.title = session.title;
      this.task.errorText = session.errorText;
      this.task.status = this.statusOfSession(session.status);
      this.task.progress = Math.max(this.task.progress, session.status === 'running' ? 45 : 100);
      this.task.reportSummary = session.lastText;
      this.persistCurrent();
    }
  }

  onSessionEvent(sessionId: string, type: string, step: BridgeStep | null, text: string,
    status: string, error: string): void {
    hilog.info(0x0001, TAG, 'task event %{public}s %{public}s', type, sessionId);
    const task = this.task !== null && this.task.taskId === sessionId ? this.task : this.findTask(sessionId);
    if (task === null) {
      hilog.warn(0x0001, TAG, 'task event without task %{public}s', sessionId);
      return;
    }
    if (type === 'tool/call') {
      hilog.info(0x0001, TAG, 'tool/call step=%{public}s currentSteps=%{public}d', step ? step.name : 'null', task.steps.length);
    }
    if (type === 'session/start') {
      task.status = 'running';
      task.addLog('ok', 'DSH 会话已启动');
      this.persistCurrent();
      return;
    }
    if (type === 'tool/call' && step !== null) {
      let existing = this.findStep(task, step.callId);
      if (existing === null) {
        const risk = this.riskOf(step.name, step.command);
        const command = commandSummary(step.command);
        let label = step.name;
        if (command.length > 0) {
          label = `${step.name} · ${Formatters.truncate(command, 42)}`;
        }
        existing = TaskStep.create(task.steps.length, label, step.name, risk.level);
        existing.stepId = step.callId;
        existing.commandText = command;
        existing.summary = command.length > 0 ? command : risk.reason;
        existing.targets = [];
        const next = task.steps.slice();
        next.push(existing);
        task.steps = next;
      }
      existing.status = 'running';
      existing.logText = step.command;
      existing.logLevel = 'info';
      task.progress = Math.min(92, 12 + task.steps.length * 8);
      task.addLog('info', `执行工具 ${step.name} · ${Formatters.truncate(step.command, 160)}`);
      this.persistCurrent();
      return;
    }
    if (type === 'tool/result' && step !== null) {
      const existing = this.findStep(task, step.callId);
      if (existing !== null) {
        existing.status = step.isError ? 'failed' : 'done';
        existing.durationMs = step.durationMs;
        existing.logText = step.result;
        existing.logLevel = step.isError ? 'danger' : 'ok';
        existing.summary = Formatters.truncate(step.result, 160);
      }
      task.addLog(step.isError ? 'danger' : 'ok',
        `${step.isError ? '失败' : '完成'} ${step.name} · ${Formatters.truncate(step.result, 160)}`);
      if (step.isError) task.errorText = Formatters.truncate(step.result, 400);
      this.persistCurrent();
      return;
    }
    if (type === 'assistant/message') {
      if (text.length > 0) {
        task.reportSummary = text;
        task.addLog('muted', Formatters.truncate(text, 1200));
        task.progress = Math.max(task.progress, 68);
        const log = task.logs;
        if (log.length > 0) log[log.length - 1].level = 'info';
        task.logs = log;
        this.persistCurrent();
      }
      return;
    }
    if (type === 'turn/end') {
      task.status = this.statusOfSession(status);
      task.errorText = error;
      task.progress = 100;
      const text = status === 'completed' ? '任务已完成' : (status === 'stopped' ? '任务已中断' : '任务失败');
      task.addLog(status === 'completed' ? 'ok' : (status === 'stopped' ? 'warn' : 'danger'),
        error.length > 0 ? `${text} · ${error}` : text);
      this.finishTask(task);
      return;
    }
  }

  onApproval(request: BridgeApproval): void {
    let task = this.task !== null && this.task.taskId === request.sessionId ? this.task : this.findTask(request.sessionId);
    if (task === null) {
      for (let i = 0; i < this.sessions.length; i++) {
        if (this.sessions[i].sessionId === request.sessionId) {
          task = this.taskFromSession(this.sessions[i]);
          this.task = task;
          break;
        }
      }
    }
    if (task === null) return;
    let step = this.findStep(task, request.callId);
    if (step === null) {
      step = TaskStep.create(task.steps.length, request.toolName, request.toolName, 'L3_HIGH');
      step.stepId = request.callId.length > 0 ? request.callId : request.approvalId;
      step.commandText = request.command;
      step.summary = request.reason;
      step.targets = [];
      const next = task.steps.slice();
      next.push(step);
      task.steps = next;
    }
    step.status = 'awaiting_approval';
    const category: ApprovalRiskCategory = request.riskCategory === 'file_delete' ? 'file_delete' :
      (request.riskCategory === 'external_send' ? 'external_send' :
        (request.riskCategory === 'system_modify' ? 'system_modify' : 'shell_exec'));
    const device = this.currentDevice();
    if (device === null) return;
    const approval = RiskApprovalRequest.create(task.taskId, step, device, category);
    approval.approvalId = request.approvalId;
    approval.commandText = request.command;
    approval.summary = request.reason;
    approval.title = request.toolName;
    approval.expiresAt = request.expiresAt;
    approval.remainingSec = Math.max(0, Math.floor((request.expiresAt - Date.now()) / 1000));
    task.approval = approval;
    task.status = 'awaiting_risk_approval';
    task.progress = Math.min(96, task.progress + 2);
    task.addLog('warn', `高危操作待审批：${request.toolName} · ${Formatters.truncate(request.command, 160)}`);
    this.task = task;
    this.persistCurrent();
    this.notifyApproval();
  }

  onApprovalCancelled(approvalId: string): void {
    if (this.task === null || this.task.approval === null) return;
    if (this.task.approval.approvalId !== approvalId) return;
    this.task.approval.status = 'expired';
    this.task.status = 'running';
    this.task.addLog('warn', '电脑端撤回了审批请求');
    this.persistCurrent();
  }

  onHistory(sessionId: string, steps: BridgeStep[], messages: BridgeMessage[]): void {
    let task: RemoteTask | null = this.task !== null && this.task.taskId === sessionId ? this.task : null;
    for (let i = 0; task === null && i < this.history.length; i++) {
      if (this.history[i].taskId === sessionId) task = this.history[i];
    }
    if (task === null) return;
    if (steps.length > 0) {
      const next: TaskStep[] = [];
      for (let i = 0; i < steps.length; i++) {
        const raw = steps[i];
        const command = commandSummary(raw.command);
        const risk = this.riskOf(raw.name, raw.command);
        const step = TaskStep.create(i, raw.name + (command.length > 0 ? ` · ${Formatters.truncate(command, 42)}` : ''),
          raw.name, risk.level);
        step.stepId = raw.callId.length > 0 ? raw.callId : `history_${i}`;
        step.commandText = command;
        step.summary = command.length > 0 ? command : risk.reason;
        step.status = raw.status === 'done' ? 'done' : (raw.status === 'failed' ? 'failed' :
          (raw.status === 'running' ? 'running' : 'pending'));
        step.durationMs = raw.durationMs;
        step.logText = raw.result;
        step.logLevel = raw.isError ? 'danger' : (raw.status === 'done' ? 'ok' : 'info');
        next.push(step);
      }
      task.steps = next;
      task.progress = Math.max(task.progress, Math.min(92, 12 + next.length * 6));
    }
    if (task.logs.length === 0 && messages.length > 0) {
      for (let i = 0; i < messages.length; i++) {
        if (messages[i].text.length > 0) task.addLog('muted', Formatters.truncate(messages[i].text, 800));
      }
    }
    this.persistCurrent();
  }

  onLatency(ms: number): void {
    this.bridgeLatency = ms;
    const device = this.currentDevice();
    if (device !== null) device.rttMs = ms;
  }

  onAutomations(items: DshAutomation[]): void {
    this.automations = items;
  }

  runAutomation(automationId: string): void {
    if (this.bridgeState === 'online') this.bridge().sendAutomationRun(automationId);
  }

  toggleAutomation(automationId: string, active: boolean): void {
    for (let i = 0; i < this.automations.length; i++) {
      if (this.automations[i].automationId === automationId) this.automations[i].active = active;
    }
    if (this.bridgeState === 'online') this.bridge().sendAutomationToggle(automationId, active);
  }

  onError(message: string): void {
    this.bridgeMessage = message;
    if (this.task !== null && this.task.isLive()) {
      this.task.addLog('danger', message);
      this.persistCurrent();
    }
  }

  private upsertSession(session: DshSession): void {
    const next: DshSession[] = [session];
    for (let i = 0; i < this.sessions.length; i++) {
      if (this.sessions[i].sessionId !== session.sessionId) next.push(this.sessions[i]);
    }
    this.sessions = next;
  }

  private statusOfSession(status: string): TaskStatus {
    if (status === 'running') return 'running';
    if (status === 'awaiting_approval') return 'awaiting_risk_approval';
    if (status === 'completed') return 'completed';
    if (status === 'stopped') return 'stopped';
    return 'failed';
  }

  private riskOf(toolName: string, command: string): StepRisk {
    const text = `${toolName} ${command}`.toLowerCase();
    if (text.includes('rm -rf') || text.includes('sudo ') || text.includes('git reset --hard') ||
      text.includes('shutdown') || text.includes('mkfs')) {
      return { level: 'L3_HIGH', reason: '删除、提权或系统级操作' };
    }
    if (toolName === 'bash' || toolName === 'pwsh' || toolName.includes('write') ||
      toolName.includes('delete') || toolName.includes('edit')) {
      return { level: 'L2_MEDIUM', reason: '会修改电脑本地文件或执行命令' };
    }
    return { level: 'L1_LOW', reason: '' };
  }

  private taskFromSession(session: DshSession): RemoteTask {
    const device = this.currentDevice();
    const task = new RemoteTask();
    task.taskId = session.sessionId;
    task.deviceId = device !== null ? device.deviceId : '';
    task.deviceName = device !== null ? device.deviceName : '电脑';
    task.title = session.title;
    task.prompt = session.prompt;
    task.templateId = 'dsh';
    task.status = this.statusOfSession(session.status);
    task.progress = session.status === 'completed' ? 100 : 10;
    task.createdAt = session.createdAt;
    task.updatedAt = session.updatedAt;
    task.reportSummary = session.lastText;
    task.errorText = session.errorText;
    task.isDemo = false;
    task.addLog('info', `DSH 会话 · ${session.stepCount} 个工具步骤`);
    if (session.lastText.length > 0) task.addLog('muted', Formatters.truncate(session.lastText, 1200));
    return task;
  }

  private syncHistoryFromSessions(): void {
    const next: RemoteTask[] = this.history.slice();
    for (let i = 0; i < this.sessions.length; i++) {
      const session = this.sessions[i];
      if (session.isLive()) continue;
      let exists = this.task !== null && this.task.taskId === session.sessionId;
      for (let j = 0; j < next.length; j++) {
        if (next[j].taskId === session.sessionId) exists = true;
      }
      if (!exists) next.unshift(this.taskFromSession(session));
    }
    if (next.length > AppConstants.MAX_HISTORY) next.splice(AppConstants.MAX_HISTORY, next.length - AppConstants.MAX_HISTORY);
    this.history = next;
  }

  private persistCurrent(): void {
    if (this.task === null) return;
    if (this.task.isLive()) {
      this.task.elapsedSec = Math.max(0, Math.floor((Date.now() - this.task.createdAt) / 1000));
    }
    this.db.saveTask(this.task).catch(() => {});
    this.syncLiveView(this.task);
    this.publishWidget();
  }

  private finishTask(task: RemoteTask): void {
    task.progress = 100;
    task.elapsedSec = Math.max(0, Math.floor((Date.now() - task.createdAt) / 1000));
    this.db.saveTask(task).catch(() => {});
    if (!task.isLive()) this.upsertHistory(task);
    this.syncLiveView(task);
    this.publishWidget();
    LiveViewService.stopAll().catch(() => {});
  }

  static defaultMcpTools(): McpTool[] {
    return [
      McpTool.create('fs', 'Filesystem', '~/Downloads, ~/Work', '目录读写', '受沙箱目录白名单约束', true),
      McpTool.create('sh', 'Terminal Shell', '受限白名单', '命令执行', '仅白名单脚本，禁止提权', true),
      McpTool.create('mail', 'Mail IMAP', '仅读取摘要', '邮件只读', '不发送、不标记、不回信', true),
      McpTool.create('git', 'Git Client', '禁止强推', '仓库操作', '禁止 force push 与分支删除', true),
      McpTool.create('screen', 'Screen Capture', '按需单帧', '屏幕只读', '不做持续串流，单帧需任务触发', true),
      McpTool.create('sql', 'Database SQL', '只读连接', '数据库只读', '默认关闭；仅允许 SELECT', false)
    ];
  }

  // ------------------------------------------------------------ window

  updateWindow(widthVp: number, heightVp: number, bp: BreakpointType, landscape: boolean): void {
    this.windowWidthVp = Math.round(widthVp);
    this.windowHeightVp = Math.round(heightVp);
    this.currentBreakpoint = bp;
    this.isLandscape = landscape;
  }

  minDeviceHint(): string {
    if (this.devices.length === 0) return '未配对';
    return `${this.devices.length} 台已签发`;
  }

  workflows(): WorkflowTemplate[] {
    return WORKFLOW_CATALOG;
  }

  recentHistory(limit: number): RemoteTask[] {
    const out: RemoteTask[] = [];
    for (let i = 0; i < this.history.length && out.length < limit; i++) {
      if (this.task !== null && this.history[i].taskId === this.task.taskId) continue;
      out.push(this.history[i]);
    }
    return out;
  }
}
