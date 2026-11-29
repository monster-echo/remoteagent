/**
 * RemoteAgent bridge for DeepSeek Harness.
 *
 * Host-side DSH bundle. It keeps one WSS connection to the RemoteAgent relay,
 * creates DSH agents/sessions in real workspaces, streams session events to the
 * phone, and routes risky tool approvals to the phone's biometric prompt.
 *
 * The plugin deliberately depends only on Node built-ins and public optionally
 * resolved DSH services (`ctx.get(...)`), so a DSH upgrade cannot break module
 * loading. Dynamic imports are used for the two value helpers.
 */

import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { execFile } from 'node:child_process';

export const inject = ['agents', 'sessions'];

const PLUGIN_VERSION = '1.0.0';
const STATE_DIR = path.join(os.homedir(), '.dsh', 'remoteagent');
const STATE_FILE = path.join(STATE_DIR, 'state.json');
const SESSIONS_FILE = path.join(STATE_DIR, 'sessions.json');
const CREDENTIAL_KEY = 'dsh-remoteagent/device';
const MAX_PROMPT = 20_000;
const MAX_TEXT = 8_000;
const APPROVAL_TTL_MS = 180_000;

const DEFAULTS = {
  relayUrl: 'wss://ali.rwecho.top/agent/v1',
  panelPort: 47821,
  autoOpenPanel: true,
  approvalMode: 'high-risk',
  deviceName: '',
};

function log(ctx, level, message) {
  try {
    const logger = ctx?.logger;
    if (logger && typeof logger[level] === 'function') logger[level]('[remoteagent] ' + message);
    else console[level === 'error' ? 'error' : 'log']('[remoteagent] ' + message);
  } catch (_) { /* logging must never break the bridge */ }
}

function b64(buf) { return Buffer.from(buf).toString('base64url'); }

function setSecureKeyFromSecret(secret) {
  const value = String(secret || '');
  const key = Buffer.from(value, 'base64url');
  return key.length === 32 ? key : null;
}

function encryptFrame(key, value) {
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const body = Buffer.concat([cipher.update(JSON.stringify(value), 'utf8'), cipher.final()]);
  return {
    t: 'enc',
    v: 2,
    iv: b64(iv),
    data: b64(Buffer.concat([body, cipher.getAuthTag()])),
  };
}

function decryptFrame(key, msg) {
  if (!msg || typeof msg.iv !== 'string' || typeof msg.data !== 'string') throw new Error('encrypted frame is incomplete');
  const iv = Buffer.from(msg.iv, 'base64url');
  const all = Buffer.from(msg.data, 'base64url');
  if (iv.length !== 12 || all.length < 17) throw new Error('encrypted frame is malformed');
  const body = all.subarray(0, all.length - 16);
  const tag = all.subarray(all.length - 16);
  const decipher = crypto.createDecipheriv('aes-256-gcm', key, iv);
  decipher.setAuthTag(tag);
  const plain = Buffer.concat([decipher.update(body), decipher.final()]).toString('utf8');
  return JSON.parse(plain);
}

function ensureDir() {
  fs.mkdirSync(STATE_DIR, { recursive: true, mode: 0o700 });
}

function readJson(file) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch (_) { return null; }
}

function writeJson(file, value) {
  ensureDir();
  const tmp = file + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(value, null, 2) + '\n', { mode: 0o600 });
  fs.renameSync(tmp, file);
}

function truncate(value, max = MAX_TEXT) {
  const text = String(value ?? '');
  return text.length <= max ? text : text.slice(0, max) + `\n…（已截断 ${text.length - max} 字）`;
}

function textOf(content) {
  if (!Array.isArray(content)) return '';
  const parts = [];
  for (const block of content) {
    if (!block || typeof block !== 'object') continue;
    if (block.type === 'text' && typeof block.text === 'string') parts.push(block.text);
    // Do not relay model reasoning/chain-of-thought to the phone. Only the
    // final answer and tool-facing text belong on the remote surface.
    else if (block.type === 'tool-result' && typeof block.text === 'string') parts.push(block.text);
  }
  return parts.join('\n');
}

function argText(args) {
  try {
    const text = typeof args === 'string' ? args : JSON.stringify(args);
    return truncate(text, 1_200);
  } catch (_) { return ''; }
}

function commandText(args) {
  const raw = argText(args);
  try {
    const parsed = typeof args === 'string' ? JSON.parse(args) : args;
    if (parsed && typeof parsed === 'object') {
      if (typeof parsed.command === 'string' && parsed.command.length > 0) return parsed.command;
      if (typeof parsed.path === 'string' && parsed.path.length > 0) return parsed.path;
      if (typeof parsed.query === 'string' && parsed.query.length > 0) return parsed.query;
      if (typeof parsed.description === 'string' && parsed.description.length > 0) return parsed.description;
      return '';
    }
  } catch (_) { /* truncated args */ }
  return raw;
}

function short(text, size = 72) {
  const oneLine = String(text || '').replace(/\s+/g, ' ').trim();
  return oneLine.length <= size ? oneLine : oneLine.slice(0, size - 1) + '…';
}

function platformLabel(platform) {
  if (platform === 'darwin') return 'macos';
  if (platform === 'win32') return 'windows';
  if (platform === 'linux') return 'linux';
  return platform || 'unknown';
}

function wsToHttp(relayUrl) {
  return String(relayUrl || DEFAULTS.relayUrl).replace(/^ws/, 'http').replace(/\/agent\/v1\/?$/, '');
}

function relayHttp(relayUrl) {
  return wsToHttp(relayUrl) + '/agent/v1';
}

function dshVersion() {
  try {
    const install = process.env.DSH_INSTALL_DIR;
    if (!install) return '';
    return JSON.parse(fs.readFileSync(path.join(install, 'package.json'), 'utf8')).version || '';
  } catch (_) { return ''; }
}

async function postJson(url, body, token) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 12_000);
  try {
    const response = await fetch(url, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        ...(token ? { authorization: `Bearer ${token}` } : {}),
      },
      body: JSON.stringify(body || {}),
      signal: controller.signal,
    });
    const data = await response.json().catch(() => ({}));
    if (!response.ok) {
      const error = new Error(data.message || `HTTP ${response.status}`);
      error.code = data.error || `HTTP_${response.status}`;
      error.status = response.status;
      throw error;
    }
    return data;
  } finally {
    clearTimeout(timer);
  }
}

function userMessage(text) {
  return {
    id: crypto.randomUUID(),
    role: 'user',
    content: [{ type: 'text', text }],
    source: { kind: 'user' },
  };
}

function callIdOf(event) {
  const value = event?.data?.callId ?? event?.data?.callId?.toString?.() ?? event?.data?.id;
  return value === undefined ? '' : String(value);
}

function eventData(event) {
  return event && typeof event === 'object' ? event.data : undefined;
}

/** Classify a tool call for the phone approval gate. */
function classify(toolName, args) {
  const name = String(toolName || '').toLowerCase();
  const raw = argText(args).toLowerCase();
  const high = [
    /(^|\s)(rm|rmdir|del|erase|format|mkfs|dd|shred)\s/,
    /rm\s+-[a-z]*r[a-z]*f|rm\s+-[a-z]*f[a-z]*r/,
    /sudo\s+|su\s+-|chmod\s+777|chown\s+-r/,
    /git\s+(reset\s+--hard|clean\s+-[a-z]*f|push\s+--force)/,
    /(shutdown|reboot|halt|poweroff|killall|pkill)\b/,
    /(curl|wget)[^|;]*\|[^|;]*(sh|bash|zsh)/,
    /(drop\s+table|truncate\s+table|delete\s+from)/,
    /:\(\)\s*\{.*\};\s*:/,
    /\/dev\/(sd|nvme|disk)|\\\\\.\\physicaldrive/,
    /remove-item\s+.*-recurse|del\s+\/[sfq]/,
  ];
  if (high.some((re) => re.test(raw))) {
    return { level: 'L3_HIGH', category: 'shell_exec', reason: '检测到删除、提权、重置或系统级命令' };
  }
  if (/(delete|remove|unlink|rmdir|patch|write|edit|move|rename)/i.test(name)) {
    return { level: 'L2_MEDIUM', category: 'file_delete', reason: '该工具会修改本地文件' };
  }
  if (/(bash|shell|terminal|pwsh|powershell|execute|computer|browser)/i.test(name)) {
    return { level: 'L2_MEDIUM', category: 'shell_exec', reason: '该工具会在电脑上执行操作' };
  }
  return { level: 'L1_LOW', category: 'read_only', reason: '' };
}

class Panel {
  constructor(bridge, port) {
    this.bridge = bridge;
    this.requestedPort = port;
    this.port = port;
    this.server = null;
    this.opened = false;
    this.html = '';
  }

  async start() {
    this.html = fs.readFileSync(new URL('./panel.html', import.meta.url), 'utf8');
    for (let attempt = 0; attempt < 8; attempt++) {
      const port = this.requestedPort + attempt;
      try {
        await new Promise((resolve, reject) => {
          const server = http.createServer((req, res) => this.handle(req, res));
          server.once('error', reject);
          server.listen(port, '127.0.0.1', () => {
            this.server = server;
            this.port = port;
            resolve();
          });
        });
        return this.port;
      } catch (error) {
        if (attempt === 7) throw error;
      }
    }
    return this.requestedPort;
  }

  url() { return `http://127.0.0.1:${this.port}/`; }

  async handle(req, res) {
    const url = new URL(req.url, this.url());
    if (url.pathname === '/api/status') {
      const data = await this.bridge.panelStatus();
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
      res.end(JSON.stringify(data));
      return;
    }
    if (url.pathname === '/api/pair' && req.method === 'POST') {
      try {
        const info = await this.bridge.refreshPairCode();
        res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ ok: true, ...info }));
      } catch (error) {
        res.writeHead(500, { 'content-type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ ok: false, message: error.message }));
      }
      return;
    }
    if (url.pathname === '/api/unpair' && req.method === 'POST') {
      try {
        await this.bridge.unpair();
        res.writeHead(200, { 'content-type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ ok: true }));
      } catch (error) {
        res.writeHead(500, { 'content-type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ ok: false, message: error.message }));
      }
      return;
    }
    if (url.pathname === '/qrcode.js') {
      res.writeHead(200, { 'content-type': 'application/javascript; charset=utf-8', 'cache-control': 'public, max-age=86400' });
      res.end(fs.readFileSync(new URL('./qrcode.js', import.meta.url), 'utf8'));
      return;
    }
    if (url.pathname === '/' || url.pathname === '/index.html') {
      res.writeHead(200, { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' });
      res.end(this.html);
      return;
    }
    res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8' });
    res.end('Not Found');
  }

  open() {
    if (this.opened) return;
    this.opened = true;
    const url = this.url();
    const command = process.platform === 'darwin' ? 'open'
      : process.platform === 'win32' ? 'cmd' : 'xdg-open';
    const args = process.platform === 'win32' ? ['/c', 'start', '', url] : [url];
    execFile(command, args, (error) => {
      if (error) this.bridge.log('warn', `无法自动打开控制台，请手动访问 ${url}`);
    });
  }

  stop() {
    if (this.server) {
      try { this.server.close(); } catch (_) {}
      this.server = null;
    }
  }
}

class Bridge {
  constructor(ctx, config) {
    this.ctx = ctx;
    this.config = { ...DEFAULTS, ...(config || {}) };
    this.deviceName = this.config.deviceName || os.hostname();
    this.state = readJson(STATE_FILE) || {};
    this.sessions = readJson(SESSIONS_FILE) || {};
    this.live = new Map();
    this.approvals = new Map();
    this.riskByCall = new Map();
    this.saveTimer = null;
    this.ws = null;
    this.relayOnline = false;
    this.controllerOnline = false;
    this.latency = 0;
    this.lastError = '';
    this.reconnectTimer = null;
    this.reconnectDelay = 800;
    this.pingTimer = null;
    this.pair = null;
    this.disposed = false;
    this.panel = new Panel(this, Number(this.config.panelPort) || DEFAULTS.panelPort);
    this.createUserMessage = userMessage;
    this.seenSessionEvents = new Set();
    this.secureKey = null;
    if (this.state.pairSecret) this.setSecureKey(this.state.pairSecret);
  }

  log(level, message) {
    log(this.ctx, level, message);
    try {
      ensureDir();
      const file = path.join(STATE_DIR, 'bridge.log');
      const line = `${new Date().toISOString()} ${level.toUpperCase()} ${message}\n`;
      fs.appendFileSync(file, line, { mode: 0o600 });
      const stat = fs.statSync(file);
      if (stat.size > 256 * 1024) {
        const keep = fs.readFileSync(file, 'utf8').split('\n').slice(-800).join('\n');
        fs.writeFileSync(file, keep, { mode: 0o600 });
      }
    } catch (_) { /* diagnostics must never break the bridge */ }
  }

  setSecureKey(secret) {
    const key = setSecureKeyFromSecret(secret);
    this.secureKey = key;
    return key !== null;
  }

  ensurePairSecret() {
    if (!this.state.pairSecret) {
      this.state.pairSecret = b64(crypto.randomBytes(32));
    }
    this.setSecureKey(this.state.pairSecret);
    return this.state.pairSecret;
  }

  async start() {
    ensureDir();
    await this.loadCredential();
    try { await this.panel.start(); }
    catch (error) { this.log('warn', `控制台端口启动失败：${error.message}`); }
    this.reconcileSessions();
    this.installSessionListener();
    this.installScheduleListener();
    this.installApprovalListener();
    this.installToolGate();
    await this.installTool();
    if (this.state.deviceToken && this.state.pairSecret) {
      this.connect();
    } else {
      await this.refreshPairCode().catch((error) => {
        this.lastError = error.message;
        this.log('error', `首次配对失败：${error.message}`);
      });
      if (this.config.autoOpenPanel) this.panel.open();
    }
  }

  reconcileSessions() {
    let changed = false;
    for (const record of Object.values(this.sessions)) {
      if (record.status !== 'running' && record.status !== 'awaiting_approval') continue;
      const live = this.ctx.agents.get?.(record.sessionId);
      if (live) continue;
      record.status = 'stopped';
      record.errorText = '电脑端 DSH 重启，会话已中断';
      record.updatedAt = Date.now();
      changed = true;
    }
    if (changed) this.saveSessions().catch(() => {});
  }

  async loadCredential() {
    try {
      const credentials = this.ctx.get('credentials');
      if (credentials && typeof credentials.readRecord === 'function') {
        const record = await credentials.readRecord(CREDENTIAL_KEY);
        const payload = record && record.payload;
        if (payload && typeof payload === 'object') {
          this.state = { ...this.state, ...payload };
        }
      }
    } catch (error) {
      this.log('warn', `读取凭证失败：${error.message}`);
    }
    if (this.state.pairSecret) this.setSecureKey(this.state.pairSecret);
    else if (this.state.deviceToken) this.log('warn', '缺少配对密钥，需要重新生成配对码');
    if (this.state.deviceToken) this.log('info', `已加载设备 ${this.state.deviceId || ''}`);
  }

  async saveCredential() {
    const payload = {
      deviceId: this.state.deviceId || '',
      deviceToken: this.state.deviceToken || '',
      deviceName: this.state.deviceName || this.deviceName,
      relayUrl: this.config.relayUrl,
      pairSecret: this.state.pairSecret || '',
    };
    writeJson(STATE_FILE, payload);
    try {
      const credentials = this.ctx.get('credentials');
      if (credentials && typeof credentials.modifyRecord === 'function') {
        await credentials.modifyRecord(CREDENTIAL_KEY, async () => ({ kind: 'grant', payload }));
      }
    } catch (error) {
      this.log('warn', `写入 DSH 凭证失败（已使用 0600 本地文件）：${error.message}`);
    }
  }

  async refreshPairCode() {
    const body = {
      deviceName: this.deviceName,
      platform: platformLabel(process.platform),
    };
    if (this.state.deviceId) body.deviceId = this.state.deviceId;
    const token = this.state.deviceToken;
    let data;
    try {
      data = await postJson(relayHttp(this.config.relayUrl) + '/pair/start', body, token);
    } catch (error) {
      if (error.status === 409 && this.state.deviceId) {
        // The saved token no longer controls the device (relay reset/revoked).
        // Start a fresh device identity; the old phone must pair again.
        this.state = { ...this.state, deviceId: '', deviceToken: '', pairSecret: '' };
        this.secureKey = null;
        data = await postJson(relayHttp(this.config.relayUrl) + '/pair/start', body);
      } else {
        throw error;
      }
    }
    this.state.deviceId = data.deviceId;
    this.state.deviceToken = data.deviceToken;
    this.state.deviceName = data.deviceName || this.deviceName;
    this.ensurePairSecret();
    await this.saveCredential();
    const pairUrl = `${data.pairUrl}&key=${encodeURIComponent(this.state.pairSecret)}`;
    this.pair = {
      deviceId: data.deviceId,
      code: data.pairCode,
      url: pairUrl,
      expiresAt: data.expiresAt,
    };
    this.lastError = '';
    this.log('info', `配对码已生成（设备 ${data.deviceId}）`);
    // The agent token is issued with the code; connect immediately so the
    // phone sees the PC online as soon as it finishes pairing.
    if (!this.ws) this.connect();
    return { ...this.pair };
  }

  async unpair() {
    const token = this.state.deviceToken;
    if (token) {
      try {
        await postJson(relayHttp(this.config.relayUrl) + '/pair/revoke', {}, token);
      } catch (error) { this.log('warn', `解除绑定请求失败：${error.message}`); }
    }
    if (this.ws) { try { this.ws.close(); } catch (_) {} }
    this.state = { ...this.state, deviceId: '', deviceToken: '', pairSecret: '' };
    this.secureKey = null;
    this.pair = null;
    this.controllerOnline = false;
    await this.saveCredential();
    await this.refreshPairCode();
    this.panel.open();
  }

  connect() {
    if (this.disposed) return;
    if (!this.state.deviceToken || !this.state.deviceId) {
      this.refreshPairCode().then(() => this.panel.open()).catch(() => {});
      return;
    }
    if (typeof WebSocket !== 'function') {
      this.lastError = '当前 DSH 运行时不支持 WebSocket';
      this.log('error', this.lastError);
      return;
    }
    this.clearReconnect();
    const base = String(this.config.relayUrl).replace(/\/$/, '');
    const url = `${base}?deviceId=${encodeURIComponent(this.state.deviceId)}&role=agent&v=2`;
    this.log('info', `连接中继 ${wsToHttp(this.config.relayUrl)}`);
    let ws;
    try {
      ws = new WebSocket(url, ['remoteagent.v2', this.state.deviceToken]);
    } catch (error) {
      this.lastError = error.message;
      this.scheduleReconnect();
      return;
    }
    this.ws = ws;
    ws.addEventListener('open', () => {
      this.relayOnline = true;
      this.lastError = '';
      this.reconnectDelay = 800;
      this.log('info', '中继已连接');
      this.send({
        t: 'hello',
        v: 2,
        role: 'agent',
        deviceId: this.state.deviceId,
        deviceName: this.state.deviceName || this.deviceName,
        platform: platformLabel(process.platform),
        pluginVersion: PLUGIN_VERSION,
        dshVersion: dshVersion(),
        workspaces: this.workspaceList().length,
        approvalMode: this.config.approvalMode,
        serverTime: Date.now(),
      });
      this.startPing();
    });
    ws.addEventListener('message', (event) => this.onFrame(event.data));
    ws.addEventListener('close', (event) => {
      this.relayOnline = false;
      this.controllerOnline = false;
      this.stopPing();
      this.ws = null;
      if (this.disposed) return;
      if (event.code === 4003) {
        this.lastError = '手机绑定已被电脑端解除';
        this.state = { ...this.state, deviceToken: '' };
        this.saveCredential().catch(() => {});
        this.refreshPairCode().then(() => this.panel.open()).catch(() => {});
        return;
      }
      if (event.code === 4001) this.log('warn', '中继连接被新实例替换，稍后重连');
      this.scheduleReconnect();
    });
    ws.addEventListener('error', () => {
      this.lastError = '中继连接失败';
      this.ws = null;
      this.stopPing();
      this.relayOnline = false;
      this.scheduleReconnect();
    });
  }

  scheduleReconnect() {
    this.clearReconnect();
    if (this.disposed) return;
    const delay = this.reconnectDelay;
    this.reconnectDelay = Math.min(30_000, Math.round(this.reconnectDelay * 1.7));
    this.reconnectTimer = setTimeout(() => this.connect(), delay);
    this.reconnectTimer.unref?.();
  }

  clearReconnect() {
    if (this.reconnectTimer) { clearTimeout(this.reconnectTimer); this.reconnectTimer = null; }
  }

  startPing() {
    this.stopPing();
    this.pingTimer = setInterval(() => {
      this.send({ t: 'ping', ts: Date.now() });
    }, 20_000);
    this.pingTimer.unref?.();
  }

  stopPing() {
    if (this.pingTimer) { clearInterval(this.pingTimer); this.pingTimer = null; }
  }

  send(value) {
    if (!this.ws || this.ws.readyState !== 1) return false;
    if (!this.secureKey) {
      this.log('warn', '未建立配对密钥，拒绝发送明文');
      return false;
    }
    try {
      const frame = encryptFrame(this.secureKey, value);
      this.ws.send(JSON.stringify(frame));
      return true;
    } catch (error) {
      this.log('warn', `加密发送失败：${error.message}`);
      return false;
    }
  }

  reply(id, ok, data, error) {
    if (!id) return;
    this.send({ t: ok ? 'response' : 'error', id, ok, data, error });
  }

  onFrame(raw) {
    let msg;
    try { msg = JSON.parse(typeof raw === 'string' ? raw : Buffer.from(raw).toString('utf8')); }
    catch (_) { return; }
    if (!msg || typeof msg !== 'object') return;
    const plainType = msg.t;
    if (plainType !== 'enc' && !String(plainType || '').startsWith('relay/')) {
      this.log('warn', '忽略未加密的应用帧');
      return;
    }
    if (msg.t === 'enc') {
      if (!this.secureKey) {
        this.log('warn', '收到加密帧但没有配对密钥');
        return;
      }
      try { msg = decryptFrame(this.secureKey, msg); }
      catch (error) { this.log('warn', `解密失败：${error.message}`); return; }
    }
    if (msg.t === 'relay/ready') {
      this.controllerOnline = !!msg.peer;
      if (msg.peer) {
        this.sendHello();
        this.resendApprovals();
      }
      return;
    }
    if (msg.t === 'relay/peer') {
      this.controllerOnline = !!msg.online;
      if (msg.online) {
        this.sendHello();
        this.resendApprovals();
      }
      return;
    }
    if (msg.t === 'relay/offline') return;
    if (msg.t === 'pong') {
      if (typeof msg.ts === 'number') this.latency = Math.max(0, Date.now() - msg.ts);
      return;
    }
    this.handle(msg).catch((error) => {
      this.log('warn', `处理 ${msg.t || 'message'} 失败：${error.message}`);
      this.reply(msg.id, false, undefined, { message: error.message });
    });
  }

  sendHello() {
    this.send({
      t: 'hello',
      v: 2,
      role: 'agent',
      deviceId: this.state.deviceId,
      deviceName: this.state.deviceName || this.deviceName,
      platform: platformLabel(process.platform),
      pluginVersion: PLUGIN_VERSION,
      dshVersion: dshVersion(),
      workspaces: this.workspaceList().length,
      approvalMode: this.config.approvalMode,
      serverTime: Date.now(),
    });
    this.sendSnapshot();
  }

  resendApprovals() {
    if (!this.controllerOnline) return;
    for (const entry of this.approvals.values()) {
      if (entry && entry.payload) this.send(entry.payload);
    }
  }

  async handle(msg) {
    switch (msg.t) {
      case 'ping':
        this.send({ t: 'pong', ts: msg.ts });
        return;
      case 'hello':
        this.sendHello();
        return;
      case 'state.request':
        this.sendSnapshot();
        this.reply(msg.id, true, { ok: true });
        return;
      case 'workspace.list':
        this.reply(msg.id, true, { workspaces: this.workspaceList() });
        return;
      case 'session.list':
        this.reply(msg.id, true, { sessions: this.sessionList(msg.workspaceId) });
        return;
      case 'session.create':
        this.reply(msg.id, true, await this.createSession(msg));
        return;
      case 'session.prompt':
        await this.promptSession(msg.sessionId, msg.text);
        this.reply(msg.id, true, { ok: true });
        return;
      case 'session.cancel':
        await this.cancelSession(msg.sessionId);
        this.reply(msg.id, true, { ok: true });
        return;
      case 'session.history': {
        const history = this.sessionHistory(msg.sessionId);
        this.send({
          t: 'session.history',
          sessionId: msg.sessionId,
          steps: history.steps,
          messages: history.messages,
        });
        this.reply(msg.id, true, { ok: true });
        return;
      }
      case 'approval.decision':
        this.resolveApproval(msg.approvalId, msg.decision === 'approve');
        this.reply(msg.id, true, { ok: true });
        return;
      case 'automation.list':
        this.reply(msg.id, true, { automations: await this.automationList() });
        return;
      case 'automation.run':
        await this.automationRun(msg.id);
        this.reply(msg.id, true, { ok: true });
        return;
      case 'automation.toggle':
        await this.automationToggle(msg.automationId, msg.active);
        this.reply(msg.id, true, { ok: true });
        return;
      case 'pair.refresh':
        this.reply(msg.id, true, await this.refreshPairCode());
        return;
      default:
        this.reply(msg.id, false, undefined, { message: `unknown message ${msg.t}` });
    }
  }

  sendSnapshot() {
    this.send({
      t: 'snapshot',
      device: this.devicePublic(),
      workspaces: this.workspaceList(),
      sessions: this.sessionList(),
      activeSessionId: this.activeSessionId(),
      automations: [],
      serverTime: Date.now(),
    });
    this.automationList().then((automations) => this.send({ t: 'automation.snapshot', automations })).catch(() => {});
  }

  devicePublic() {
    return {
      deviceId: this.state.deviceId,
      deviceName: this.state.deviceName || this.deviceName,
      platform: platformLabel(process.platform),
      pluginVersion: PLUGIN_VERSION,
      dshVersion: dshVersion(),
      relayOnline: this.relayOnline,
      controllerOnline: this.controllerOnline,
      latency: this.latency,
      approvalMode: this.config.approvalMode,
      pairCode: this.pair && this.pair.expiresAt > Date.now() ? this.pair.code : '',
      pairUrl: this.pair && this.pair.expiresAt > Date.now() ? this.pair.url : '',
      pairExpiresAt: this.pair ? this.pair.expiresAt : 0,
    };
  }

  workspaceList() {
    try {
      const registry = this.ctx.get('workspaceRegistry');
      if (registry && typeof registry.list === 'function') {
        return registry.list().map((workspace) => ({
          workspaceId: workspace.id,
          title: workspace.title,
          path: workspace.path,
          sessionCount: Array.isArray(workspace.sessionIds) ? workspace.sessionIds.length : 0,
          status: 'ok',
        }));
      }
    } catch (error) {
      this.log('warn', `读取 DSH 工作区失败：${error.message}`);
    }
    // Fallback: group remote sessions by cwd when the desktop profile has no
    // workspace registry mounted (e.g. headless SDK profile).
    const map = new Map();
    for (const record of Object.values(this.sessions)) {
      if (!record.cwd) continue;
      if (!map.has(record.cwd)) {
        map.set(record.cwd, {
          workspaceId: 'cwd_' + crypto.createHash('sha1').update(record.cwd).digest('hex').slice(0, 12),
          title: path.basename(record.cwd) || record.cwd,
          path: record.cwd,
          sessionCount: 0,
          status: 'ok',
        });
      }
      map.get(record.cwd).sessionCount += 1;
    }
    return [...map.values()];
  }

  findWorkspace(workspaceId) {
    return this.workspaceList().find((w) => w.workspaceId === workspaceId) || null;
  }

  sessionList(workspaceId) {
    const all = Object.values(this.sessions)
      .filter((s) => !workspaceId || s.workspaceId === workspaceId)
      .sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
    return all.slice(0, 100).map((s) => this.publicSession(s));
  }

  publicSession(record) {
    return {
      sessionId: record.sessionId,
      workspaceId: record.workspaceId,
      title: record.title || short(record.prompt || '未命名任务', 40),
      prompt: record.prompt || '',
      status: record.status || 'unknown',
      createdAt: record.createdAt || 0,
      updatedAt: record.updatedAt || 0,
      stepCount: Array.isArray(record.steps) ? record.steps.length : 0,
      lastText: truncate(record.lastText || '', 400),
      errorText: record.errorText || '',
      cwd: record.cwd || '',
    };
  }

  activeSessionId() {
    let best = null;
    for (const record of Object.values(this.sessions)) {
      if (record.status === 'running' || record.status === 'awaiting_approval') {
        if (!best || (record.updatedAt || 0) > (best.updatedAt || 0)) best = record;
      }
    }
    return best ? best.sessionId : '';
  }

  async createSession(msg) {
    const prompt = String(msg.prompt || '').trim();
    if (!prompt) throw new Error('任务内容不能为空');
    if (prompt.length > MAX_PROMPT) throw new Error(`任务内容不能超过 ${MAX_PROMPT} 字`);
    const workspace = msg.workspaceId ? this.findWorkspace(msg.workspaceId) : this.workspaceList()[0];
    if (!workspace) throw new Error('电脑端还没有 DSH 工作区，请先在 DeepSeek Harness 中打开一个项目目录');
    const sessionController = this.ctx.get('sessionController');
    let sessionId;
    let handle = null;
    try {
      if (sessionController && typeof sessionController.create === 'function') {
        // This is the same path the DSH UI uses: it applies the agent preset
        // (tools, skills, prompt) and the configured default model. Creating a
        // bare ctx.agents agent would give the remote session no file/shell
        // tools, which is not a useful product.
        const requested = typeof msg.clientSessionId === 'string' && msg.clientSessionId.length > 0
          ? msg.clientSessionId : undefined;
        const created = await sessionController.create({
          workspaceId: workspace.workspaceId,
          ...(requested ? { sessionId: requested } : {}),
        });
        sessionId = String(created.sessionId);
      } else {
        sessionId = crypto.randomUUID();
        const selection = this.ctx.get('agentDefaultModel')?.currentSelection?.();
        handle = await this.ctx.agents.create({
          sessionId,
          meta: { cwd: workspace.path },
          ...(selection ? { agentOptions: selection } : {}),
        });
      }
    } catch (error) {
      throw new Error(`创建 DSH 会话失败：${error.message}`);
    }
    const record = {
      sessionId,
      workspaceId: workspace.workspaceId,
      workspacePath: workspace.path,
      title: short(msg.title || prompt, 48),
      prompt,
      status: 'running',
      createdAt: Date.now(),
      updatedAt: Date.now(),
      steps: [],
      messages: [],
      lastText: '',
      errorText: '',
    };
    this.sessions[sessionId] = record;
    this.live.set(sessionId, { handle, agent: handle ? handle.agent : this.ctx.agents.get?.(sessionId) });
    await this.attachWorkspace(workspace, sessionId);
    await this.saveSessions();
    this.send({ t: 'session.created', clientSessionId: msg.clientSessionId || '', session: this.publicSession(record) });
    this.send({ t: 'session.event', sessionId, event: { type: 'session/start', status: 'running' } });
    try {
      if (sessionController && typeof sessionController.prompt === 'function') {
        await sessionController.prompt({
          requestId: crypto.randomUUID(),
          sessionId,
          mode: 'queue',
          content: [{ type: 'text', text: prompt }],
        }, new AbortController().signal);
      } else {
        const agent = handle ? handle.agent : this.ctx.agents.get?.(sessionId);
        if (!agent) throw new Error('会话未能激活');
        agent.followup(this.createUserMessage(prompt));
      }
    } catch (error) {
      const detail = error && error.stack ? String(error.stack) : String(error && error.message || error);
      this.log('error', '发送任务失败 ' + detail);
      record.status = 'failed';
      record.errorText = detail.slice(0, 4000);
      record.updatedAt = Date.now();
      await this.saveSessions();
      throw new Error(`发送任务失败：${error && error.message ? error.message : error}`);
    }
    return { session: this.publicSession(record) };
  }

  async attachWorkspace(workspace, sessionId) {
    try {
      const registry = this.ctx.get('workspaceRegistry');
      if (!registry || typeof registry.list !== 'function') return;
      const liveWorkspace = registry.list().find((w) => String(w.id) === String(workspace.workspaceId));
      if (liveWorkspace && typeof liveWorkspace.attachSession === 'function') {
        await liveWorkspace.attachSession(sessionId);
      }
    } catch (error) {
      this.log('warn', `将会话挂到 DSH 工作区失败：${error.message}`);
    }
  }

  async promptSession(sessionId, text) {
    const value = String(text || '').trim();
    if (!value) throw new Error('内容不能为空');
    if (value.length > MAX_PROMPT) throw new Error('内容过长');
    const record = this.sessions[sessionId];
    if (!record) throw new Error('会话不存在');
    const sessionController = this.ctx.get('sessionController');
    record.status = 'running';
    record.updatedAt = Date.now();
    record.errorText = '';
    await this.saveSessions();
    if (sessionController && typeof sessionController.prompt === 'function') {
      // Let the controller resolve/resume the session and apply the preset.
      await sessionController.prompt({
        requestId: crypto.randomUUID(),
        sessionId,
        mode: 'queue',
        content: [{ type: 'text', text: value }],
      }, new AbortController().signal);
    } else {
      let entry = this.live.get(sessionId);
      let agent = entry?.agent || this.ctx.agents.get?.(sessionId);
      if (!agent) {
        const selection = this.ctx.get('agentDefaultModel')?.currentSelection?.();
        const resumed = await this.ctx.agents.resume({
          resumeSessionId: sessionId,
          ...(selection ? { agentOptions: selection } : {}),
        });
        agent = resumed.agent;
        this.live.set(sessionId, { handle: resumed, agent });
      }
      agent.followup(this.createUserMessage(value));
    }
    this.send({ t: 'session.event', sessionId, event: { type: 'session/start', status: 'running' } });
  }

  async cancelSession(sessionId) {
    let cancelled = false;
    const sessionController = this.ctx.get('sessionController');
    if (sessionController && typeof sessionController.cancel === 'function') {
      try {
        sessionController.cancel({ sessionId });
        cancelled = true;
      } catch (error) {
        this.log('warn', `sessionController.cancel failed: ${error.message}`);
      }
    }
    const entry = this.live.get(sessionId);
    if (!cancelled && entry?.agent) {
      entry.agent.cancel({ kind: 'user' });
      cancelled = true;
    }
    const record = this.sessions[sessionId];
    if (record) {
      record.status = 'stopped';
      record.errorText = '用户急停';
      record.updatedAt = Date.now();
      await this.saveSessions();
      this.send({ t: 'session.updated', session: this.publicSession(record) });
      this.send({ t: 'session.event', sessionId, event: { type: 'turn/end', status: 'stopped', reason: 'aborted', error: '用户急停' } });
    }
    if (!cancelled) throw new Error('会话当前离线');
  }

  sessionHistory(sessionId) {
    const record = this.sessions[sessionId];
    if (!record) return { session: null, steps: [], messages: [] };
    return {
      session: this.publicSession(record),
      steps: Array.isArray(record.steps) ? record.steps.slice(-80) : [],
      messages: Array.isArray(record.messages) ? record.messages.slice(-80) : [],
    };
  }

  installScheduleListener() {
    this.ctx.effect(() => {
      const off = this.ctx.on('schedule/changed', () => {
        this.automationList().then((items) => this.send({ t: 'automation.snapshot', automations: items })).catch(() => {});
      });
      return () => { if (typeof off === 'function') off(); };
    });
  }

  installSessionListener() {
    this.ctx.effect(() => {
      const off = this.ctx.on('session/event', (session, event) => {
        try { this.onSessionEvent(session, event); } catch (error) { this.log('warn', `session event: ${error.message}`); }
      });
      return () => { if (typeof off === 'function') off(); };
    });
  }

  onSessionEvent(session, event) {
    if (!session || !event) return;
    const sessionId = String(session.id ?? session.sessionId ?? '');
    const record = this.sessions[sessionId];
    if (!record) return;
    const data = eventData(event) || {};
    const type = event.type;
    if (type === 'session/title' && data.title) {
      record.title = String(data.title);
    } else if (type === 'turn/start') {
      record.status = 'running';
      record.turn = data.turn;
      this.send({ t: 'session.event', sessionId, event: { type, turn: data.turn, status: 'running' } });
    } else if (type === 'step/start') {
      this.send({ t: 'session.event', sessionId, event: { type, turn: data.turn, step: data.step } });
    } else if (type === 'tool/call') {
      const step = {
        callId: callIdOf(event),
        name: data.name || 'tool',
        command: argText(data.arguments),
        status: 'running',
        startedAt: Date.now(),
        result: '',
        isError: false,
      };
      record.steps.push(step);
      record.updatedAt = Date.now();
      this.send({ t: 'session.event', sessionId, event: { type, step } });
      this.saveSessionsSoon();
    } else if (type === 'tool/result') {
      const callId = callIdOf(event);
      const step = record.steps.find((s) => s.callId === callId) || record.steps[record.steps.length - 1];
      if (step) {
        step.status = data.message?.isError ? 'failed' : 'done';
        step.isError = !!data.message?.isError;
        step.result = truncate(textOf(data.message?.content) || data.error?.reason || '', 2_000);
        step.durationMs = Date.now() - (step.startedAt || Date.now());
      }
      record.updatedAt = Date.now();
      this.send({ t: 'session.event', sessionId, event: { type, step } });
      this.saveSessionsSoon();
    } else if (type === 'assistant/message') {
      const text = textOf(data.message?.content);
      if (text) {
        record.lastText = text;
        record.messages.push({ role: 'assistant', text: truncate(text, MAX_TEXT), ts: Date.now(), turn: data.turn, step: data.step });
        if (record.messages.length > 120) record.messages.splice(0, record.messages.length - 120);
        this.send({ t: 'session.event', sessionId, event: { type, text: truncate(text, MAX_TEXT), turn: data.turn, step: data.step } });
        this.saveSessionsSoon();
      }
    } else if (type === 'assistant/attempt' && data.error) {
      record.errorText = String(data.error.message || '模型请求失败');
      this.send({ t: 'session.event', sessionId, event: { type, error: record.errorText } });
    } else if (type === 'turn/end') {
      const reason = data.reason || {};
      const kind = reason.kind || 'completed';
      record.status = kind === 'completed' ? 'completed' : kind === 'aborted' ? 'stopped' : 'failed';
      record.updatedAt = Date.now();
      record.errorText = kind === 'error' ? String(reason.error?.message || reason.error?.code || '任务失败') : '';
      this.send({ t: 'session.event', sessionId, event: { type, status: record.status, reason: kind, error: record.errorText } });
      this.saveSessions().catch(() => {});
      this.sendSnapshotLight(record);
    } else if (type === 'deliverables/presented' || type === 'workspace/changes') {
      this.send({ t: 'session.event', sessionId, event: { type, data } });
    } else if (type === 'approval/asked' || type === 'approval/decided') {
      this.send({ t: 'session.event', sessionId, event: { type, data } });
    }
  }

  sendSnapshotLight(record) {
    this.send({ t: 'session.updated', session: this.publicSession(record) });
  }

  installApprovalListener() {
    this.ctx.effect(() => {
      const off = this.ctx.on('approval/request', (request, next) => {
        if (!request || !request.agent || !this.sessions[String(request.agent.id)]) return next();
        return this.askPhone(request);
      }, { prepend: true });
      return () => { if (typeof off === 'function') off(); };
    });
  }

  askPhone(request) {
    if (!this.controllerOnline) {
      this.send({ t: 'approval.unavailable', sessionId: String(request.agent.id) });
      return Promise.resolve('unavailable');
    }
    const approvalId = crypto.randomUUID();
    const sessionId = String(request.agent.id);
    const record = this.sessions[sessionId];
    const callId = String(request.callId || '');
    const classified = this.riskByCall.get(callId);
    const risk = classified || classify(request.toolName, request);
    const command = classified?.command || argText(request.reason || '');
    const payload = {
      t: 'approval.request',
      approvalId,
      callId,
      sessionId,
      toolName: request.toolName,
      reason: request.reason || risk.reason || '该操作需要确认',
      command,
      riskLevel: risk.level,
      riskCategory: risk.category,
      expiresAt: Date.now() + APPROVAL_TTL_MS,
    };
    this.send(payload);
    if (record) {
      record.status = 'awaiting_approval';
      record.updatedAt = Date.now();
      this.sendSnapshotLight(record);
    }
    return new Promise((resolve) => {
      const timer = setTimeout(() => {
        this.approvals.delete(approvalId);
        this.riskByCall.delete(callId);
        resolve('cancelled');
      }, APPROVAL_TTL_MS);
      const onAbort = () => {
        clearTimeout(timer);
        this.approvals.delete(approvalId);
        this.riskByCall.delete(callId);
        this.send({ t: 'approval.cancelled', approvalId });
        resolve('cancelled');
      };
      request.signal?.addEventListener?.('abort', onAbort, { once: true });
      this.approvals.set(approvalId, {
        payload,
        resolve: (allowed) => {
          clearTimeout(timer);
          request.signal?.removeEventListener?.('abort', onAbort);
          this.approvals.delete(approvalId);
          this.riskByCall.delete(callId);
          if (record && record.status === 'awaiting_approval') {
            record.status = 'running';
            record.updatedAt = Date.now();
            this.sendSnapshotLight(record);
          }
          resolve(allowed ? 'allowed-once' : 'rejected');
        },
      });
    });
  }

  resolveApproval(approvalId, allowed) {
    const entry = this.approvals.get(approvalId);
    if (!entry) return;
    entry.resolve(allowed);
  }

  installToolGate() {
    this.ctx.effect(() => {
      const off = this.ctx.on('tools/pre-execute', (exec, next) => {
        try {
          const agentId = exec.agent ? String(exec.agent.id) : '';
          if (!agentId || !this.sessions[agentId]) return next();
          if (this.config.approvalMode === 'off') return next();
          const risk = classify(exec.name, exec.arguments);
          if (risk.level === 'L3_HIGH' || this.config.approvalMode === 'all') {
            const callId = String(exec.callId || '');
            if (callId) this.riskByCall.set(callId, { ...risk, command: commandText(exec.arguments), toolName: exec.name });
            return Promise.resolve({
              kind: 'ask',
              reason: `RemoteAgent 手机审批：${risk.reason || exec.name}`,
              displayReason: { en: `RemoteAgent approval: ${exec.name}`, zh: `随手派手机审批：${exec.name}` },
            });
          }
          return next();
        } catch (_) {
          return next();
        }
      }, { prepend: true });
      return () => { if (typeof off === 'function') off(); };
    });
  }

  async installTool() {
    try {
      const module = await import('@deepseek-ai/dsh-tools');
      const tools = this.ctx.get('tools');
      if (!module?.defineTool || !tools?.register) return;
      const tool = module.defineTool({
        name: 'remoteagent_connect',
        description: 'Show the RemoteAgent PC pairing/connection page and current relay status.',
        parameters: {},
        output: { schema: { type: 'string' }, render: (_args, value) => [{ type: 'text', text: value }] },
        execute: async () => {
          this.panel.open();
          const status = await this.panelStatus();
          return `RemoteAgent 控制台：${this.panel.url()}\n状态：${status.relayOnline ? '已连接中继' : '等待连接'}\n设备：${status.deviceName || this.deviceName}\n${status.pairCode ? `配对码：${status.pairCode}` : '手机已绑定'}`;
        },
      });
      const off = tools.register(tool);
      this.log('info', '已注册 remoteagent_connect 工具');
      this.ctx.effect(() => () => { if (typeof off === 'function') off(); });
    } catch (_) {
      // Optional convenience tool; the bridge works without it.
    }
  }

  async automationList() {
    try {
      const schedule = this.ctx.get('schedule');
      if (!schedule || typeof schedule.list !== 'function') return [];
      const result = await schedule.list({ limit: 50 });
      const list = result?.tasks || result?.items || [];
      return list.map((task) => ({
        automationId: String(task.id || task.taskId || ''),
        title: task.title || '未命名自动化',
        prompt: task.prompt || '',
        active: task.active !== false,
        nextAt: task.nextAt || 0,
        schedule: task.timing?.kind || '',
        target: task.target?.kind || '',
      }));
    } catch (error) {
      this.log('warn', `读取自动化失败：${error.message}`);
      return [];
    }
  }

  async automationRun(id) {
    const schedule = this.ctx.get('schedule');
    if (!schedule || typeof schedule.run !== 'function') throw new Error('当前 DSH 未启用自动化');
    await schedule.run({ id });
  }

  async automationToggle(id, active) {
    const schedule = this.ctx.get('schedule');
    if (!schedule || typeof schedule.edit !== 'function') throw new Error('当前 DSH 未启用自动化');
    await schedule.edit({ id, action: 'update', patch: { active: !!active } });
  }

  async panelStatus() {
    const pairValid = this.pair && this.pair.expiresAt > Date.now();
    return {
      ...this.devicePublic(),
      panelUrl: this.panel.url(),
      pairCode: pairValid ? this.pair.code : '',
      pairUrl: pairValid ? this.pair.url : '',
      pairExpiresAt: pairValid ? this.pair.expiresAt : 0,
      lastError: this.lastError,
      sessions: Object.keys(this.sessions).length,
      workspaces: this.workspaceList().length,
    };
  }

  saveSessionsSoon() {
    if (this.saveTimer) return;
    this.saveTimer = setTimeout(() => {
      this.saveTimer = null;
      this.saveSessions().catch(() => {});
    }, 600);
    this.saveTimer.unref?.();
  }

  async saveSessions() {
    // Keep the file bounded; the full transcript remains in DSH's session log.
    const entries = Object.values(this.sessions)
      .sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0))
      .slice(0, 60);
    const next = {};
    for (const entry of entries) next[entry.sessionId] = entry;
    this.sessions = next;
    writeJson(SESSIONS_FILE, next);
  }

  dispose() {
    this.disposed = true;
    if (this.saveTimer) { clearTimeout(this.saveTimer); this.saveTimer = null; }
    this.clearReconnect();
    this.stopPing();
    if (this.ws) { try { this.ws.close(); } catch (_) {} this.ws = null; }
    for (const entry of this.approvals.values()) {
      try { entry.resolve(false); } catch (_) {}
    }
    this.approvals.clear();
    for (const live of this.live.values()) {
      // Do not dispose DSH sessions on plugin unload; they are the user's
      // durable work. Only stop our references.
      live.agent = null;
    }
    this.live.clear();
    this.panel.stop();
  }
}

export async function apply(ctx, config = {}) {
  const bridge = new Bridge(ctx, config);
  ctx.effect(() => () => bridge.dispose());
  await bridge.start();
  log(ctx, 'info', `已启动 RemoteAgent bridge v${PLUGIN_VERSION}`);
}
