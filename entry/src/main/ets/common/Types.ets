/**
 * RemoteAgent 全局领域模型。
 *
 * 约束：
 * 1. 所有 UI 可观察对象用 @ObservedV2 + @Trace（深度观察步骤、审批倒计时等嵌套字段）。
 * 2. 持久化一律走显式 Snapshot 编解码，不直接 JSON.stringify 带装饰器的类，
 *    避免版本升级时字段漂移与循环引用。
 */

export type DevicePlatform = 'harmony_pc' | 'windows' | 'macos' | 'linux';
export type ConnectionMode = 'lan_direct' | 'softbus_direct' | 'cloud_relay' | 'offline';
export type RiskLevel = 'L1_LOW' | 'L2_MEDIUM' | 'L3_HIGH';
export type TaskStatus =
  | 'planning'
  | 'awaiting_plan_confirm'
  | 'running'
  | 'awaiting_risk_approval'
  | 'completed'
  | 'stopped'
  | 'failed';
export type StepStatus = 'pending' | 'running' | 'awaiting_approval' | 'done' | 'skipped' | 'failed' | 'cancelled';
export type ApprovalRiskCategory = 'file_delete' | 'shell_exec' | 'external_send' | 'system_modify';
export type ApprovalStatus = 'pending' | 'approved' | 'rejected' | 'expired';
export type ThemeMode = 'light' | 'dark' | 'system';
export type ProTier = 'free' | 'pro_monthly' | 'pro_yearly';
export type ModelProviderMode = 'official' | 'byok';
export type ModelEngineId = 'official' | 'deepseek' | 'openai' | 'ollama';
export type LogLevel = 'info' | 'ok' | 'warn' | 'danger' | 'muted';
export type AuditCategory =
  | 'plan'
  | 'execute'
  | 'approval'
  | 'kill'
  | 'pair'
  | 'security'
  | 'mcp'
  | 'settings'
  | 'pro'
  | 'artifact';

export interface SandboxDirectory {
  path: string;
  permission: 'read_only' | 'read_write';
}

@ObservedV2
export class PairedDevice {
  @Trace deviceId: string = '';
  @Trace deviceName: string = '';
  @Trace platform: DevicePlatform = 'macos';
  @Trace agentVersion: string = '1.0.0';
  @Trace dshVersion: string = '';
  @Trace pluginVersion: string = '';
  @Trace bridgeTokenCipher: string = '';
  @Trace pairKeyCipher: string = '';
  @Trace relayUrl: string = '';
  @Trace publicKeyFingerprint: string = '';
  @Trace connectionMode: ConnectionMode = 'lan_direct';
  @Trace rttMs: number = 0;
  @Trace isDefault: boolean = false;
  @Trace sandboxDirs: SandboxDirectory[] = [];
  @Trace lastSeenAt: number = 0;
  @Trace certificateSerial: string = '';
  @Trace pairedAt: number = 0;
  @Trace isDemo: boolean = false;

  static create(name: string, platform: DevicePlatform, mode: ConnectionMode, rtt: number,
    dirs: SandboxDirectory[], demo: boolean): PairedDevice {
    const dev = new PairedDevice();
    dev.deviceId = `dev_${Date.now().toString(36)}_${Math.floor(Math.random() * 9999)}`;
    dev.deviceName = name;
    dev.platform = platform;
    dev.connectionMode = mode;
    dev.rttMs = rtt;
    dev.sandboxDirs = dirs;
    dev.lastSeenAt = Date.now();
    dev.certificateSerial = PairedDevice.randomHex(12);
    dev.publicKeyFingerprint = PairedDevice.fingerprint(dev.certificateSerial);
    dev.pairedAt = Date.now();
    dev.isDemo = demo;
    return dev;
  }

  static randomHex(bytes: number): string {
    let out = '';
    for (let i = 0; i < bytes; i++) {
      out += Math.floor(Math.random() * 256).toString(16).padStart(2, '0');
    }
    return out.toUpperCase();
  }

  static fingerprint(seed: string): string {
    const raw = `ED25519:${seed}`;
    let h1 = 0x811c9dc5;
    for (let i = 0; i < raw.length; i++) {
      h1 = (h1 ^ raw.charCodeAt(i)) >>> 0;
      h1 = Math.imul(h1, 0x01000193) >>> 0;
    }
    let h2 = 0x1000193;
    for (let i = raw.length - 1; i >= 0; i--) {
      h2 = (h2 ^ raw.charCodeAt(i)) >>> 0;
      h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
    }
    return (h1.toString(16).padStart(8, '0') + h2.toString(16).padStart(8, '0') +
      h1.toString(16).padStart(8, '0') + h2.toString(16).padStart(8, '0')).toUpperCase();
  }

  isOnline(): boolean {
    return this.connectionMode !== 'offline';
  }

  modeLabel(): string {
    if (this.connectionMode === 'lan_direct') return '直连';
    if (this.connectionMode === 'softbus_direct') return '软总线';
    if (this.connectionMode === 'cloud_relay') return '中继';
    return '离线';
  }

  platformLabel(): string {
    if (this.platform === 'harmony_pc') return 'HarmonyOS PC';
    if (this.platform === 'windows') return 'Windows';
    if (this.platform === 'linux') return 'Linux';
    return 'macOS';
  }

  toSnapshot(): DeviceSnapshot {
    const dirs: SandboxDirectory[] = [];
    for (let i = 0; i < this.sandboxDirs.length; i++) {
      dirs.push({ path: this.sandboxDirs[i].path, permission: this.sandboxDirs[i].permission });
    }
    const snap: DeviceSnapshot = {
      deviceId: this.deviceId,
      deviceName: this.deviceName,
      platform: this.platform,
      agentVersion: this.agentVersion,
      dshVersion: this.dshVersion,
      pluginVersion: this.pluginVersion,
      bridgeTokenCipher: this.bridgeTokenCipher,
      pairKeyCipher: this.pairKeyCipher,
      relayUrl: this.relayUrl,
      publicKeyFingerprint: this.publicKeyFingerprint,
      connectionMode: this.connectionMode,
      rttMs: this.rttMs,
      isDefault: this.isDefault,
      sandboxDirs: dirs,
      lastSeenAt: this.lastSeenAt,
      certificateSerial: this.certificateSerial,
      pairedAt: this.pairedAt,
      isDemo: this.isDemo
    };
    return snap;
  }

  static fromSnapshot(s: DeviceSnapshot): PairedDevice {
    const dev = new PairedDevice();
    dev.deviceId = s.deviceId;
    dev.deviceName = s.deviceName;
    dev.platform = s.platform;
    dev.agentVersion = s.agentVersion;
    dev.dshVersion = s.dshVersion ? s.dshVersion : '';
    dev.pluginVersion = s.pluginVersion ? s.pluginVersion : '';
    dev.bridgeTokenCipher = s.bridgeTokenCipher ? s.bridgeTokenCipher : '';
    dev.pairKeyCipher = s.pairKeyCipher ? s.pairKeyCipher : '';
    dev.relayUrl = s.relayUrl ? s.relayUrl : '';
    dev.publicKeyFingerprint = s.publicKeyFingerprint;
    dev.connectionMode = s.connectionMode;
    dev.rttMs = typeof s.rttMs === 'number' ? s.rttMs : 0;
    dev.isDefault = s.isDefault === true;
    dev.sandboxDirs = s.sandboxDirs ? s.sandboxDirs : [];
    dev.lastSeenAt = typeof s.lastSeenAt === 'number' ? s.lastSeenAt : 0;
    dev.certificateSerial = s.certificateSerial ? s.certificateSerial : '';
    dev.pairedAt = typeof s.pairedAt === 'number' ? s.pairedAt : 0;
    dev.isDemo = s.isDemo === true;
    return dev;
  }
}

export interface DeviceSnapshot {
  deviceId: string;
  deviceName: string;
  platform: DevicePlatform;
  agentVersion: string;
  dshVersion?: string;
  pluginVersion?: string;
  bridgeTokenCipher?: string;
  pairKeyCipher?: string;
  relayUrl?: string;
  publicKeyFingerprint: string;
  connectionMode: ConnectionMode;
  rttMs: number;
  isDefault: boolean;
  sandboxDirs: SandboxDirectory[];
  lastSeenAt: number;
  certificateSerial: string;
  pairedAt: number;
  isDemo: boolean;
}

@ObservedV2
export class TaskStep {
  @Trace stepId: string = '';
  @Trace index: number = 0;
  @Trace title: string = '';
  /** 如 filesystem.move / shell.whitelist / mcp.mail */
  @Trace toolName: string = '';
  @Trace riskLevel: RiskLevel = 'L1_LOW';
  @Trace status: StepStatus = 'pending';
  @Trace metric: string = '';
  @Trace doneMetric: string = '';
  @Trace summary: string = '';
  @Trace durationMs: number = 0;
  @Trace plannedMs: number = 0;
  @Trace logText: string = '';
  @Trace logLevel: LogLevel = 'info';
  @Trace targets: string[] = [];
  @Trace commandText: string = '';

  static create(index: number, title: string, toolName: string, risk: RiskLevel): TaskStep {
    const step = new TaskStep();
    step.stepId = `step_${Date.now().toString(36)}_${index}`;
    step.index = index;
    step.title = title;
    step.toolName = toolName;
    step.riskLevel = risk;
    return step;
  }

  riskLabel(): string {
    if (this.riskLevel === 'L3_HIGH') return '高危';
    if (this.riskLevel === 'L2_MEDIUM') return '中风险';
    return '低风险';
  }

  toSnapshot(): StepSnapshot {
    const targets: string[] = [];
    for (let i = 0; i < this.targets.length; i++) {
      targets.push(this.targets[i]);
    }
    const snap: StepSnapshot = {
      stepId: this.stepId,
      index: this.index,
      title: this.title,
      toolName: this.toolName,
      riskLevel: this.riskLevel,
      status: this.status,
      metric: this.metric,
      doneMetric: this.doneMetric,
      summary: this.summary,
      durationMs: this.durationMs,
      plannedMs: this.plannedMs,
      logText: this.logText,
      logLevel: this.logLevel,
      targets: targets,
      commandText: this.commandText
    };
    return snap;
  }

  static fromSnapshot(s: StepSnapshot): TaskStep {
    const step = new TaskStep();
    step.stepId = s.stepId;
    step.index = typeof s.index === 'number' ? s.index : 0;
    step.title = s.title;
    step.toolName = s.toolName;
    step.riskLevel = s.riskLevel ? s.riskLevel : 'L1_LOW';
    step.status = s.status ? s.status : 'pending';
    step.metric = s.metric ? s.metric : '';
    step.doneMetric = s.doneMetric ? s.doneMetric : '';
    step.summary = s.summary ? s.summary : '';
    step.durationMs = typeof s.durationMs === 'number' ? s.durationMs : 0;
    step.plannedMs = typeof s.plannedMs === 'number' ? s.plannedMs : 0;
    step.logText = s.logText ? s.logText : '';
    step.logLevel = s.logLevel ? s.logLevel : 'info';
    step.targets = s.targets ? s.targets : [];
    step.commandText = s.commandText ? s.commandText : '';
    return step;
  }
}

export interface StepSnapshot {
  stepId: string;
  index: number;
  title: string;
  toolName: string;
  riskLevel: RiskLevel;
  status: StepStatus;
  metric: string;
  doneMetric: string;
  summary: string;
  durationMs: number;
  plannedMs: number;
  logText: string;
  logLevel: LogLevel;
  targets: string[];
  commandText: string;
}

@ObservedV2
export class RiskApprovalRequest {
  @Trace approvalId: string = '';
  @Trace taskId: string = '';
  @Trace stepId: string = '';
  @Trace deviceId: string = '';
  @Trace deviceName: string = '';
  @Trace riskCategory: ApprovalRiskCategory = 'file_delete';
  @Trace title: string = '';
  @Trace summary: string = '';
  @Trace toolName: string = '';
  @Trace targets: string[] = [];
  @Trace commandText: string = '';
  @Trace commandHash: string = '';
  @Trace createdAt: number = 0;
  @Trace expiresAt: number = 0;
  @Trace remainingSec: number = 180;
  @Trace status: ApprovalStatus = 'pending';

  static create(taskId: string, step: TaskStep, device: PairedDevice, category: ApprovalRiskCategory): RiskApprovalRequest {
    const req = new RiskApprovalRequest();
    req.approvalId = `ap_${Date.now().toString(36)}_${Math.floor(Math.random() * 9999)}`;
    req.taskId = taskId;
    req.stepId = step.stepId;
    req.deviceId = device.deviceId;
    req.deviceName = device.deviceName;
    req.riskCategory = category;
    req.title = step.title;
    req.toolName = step.toolName;
    req.summary = step.summary.length > 0 ? step.summary : step.title;
    req.targets = step.targets;
    req.commandText = step.commandText;
    req.commandHash = RiskApprovalRequest.digest(taskId, step.stepId, step.commandText, step.targets);
    req.createdAt = Date.now();
    req.expiresAt = Date.now() + 180 * 1000;
    req.remainingSec = 180;
    return req;
  }

  /** 审批载荷摘要：绑定任务、步骤、命令与受影响目标，审批时必须重算比对。 */
  static digest(taskId: string, stepId: string, commandText: string, targets: string[]): string {
    let joined = '';
    for (let i = 0; i < targets.length; i++) {
      joined += `${targets[i]}|`;
    }
    return PairedDevice.fingerprint(`${taskId}|${stepId}|${commandText}|${joined}`);
  }

  riskLabel(): string {
    if (this.riskCategory === 'file_delete') return '文件删除';
    if (this.riskCategory === 'shell_exec') return '命令执行';
    if (this.riskCategory === 'external_send') return '数据外发';
    return '系统修改';
  }

  isExpired(): boolean {
    return Date.now() > this.expiresAt;
  }

  toSnapshot(): ApprovalSnapshot {
    const targets: string[] = [];
    for (let i = 0; i < this.targets.length; i++) {
      targets.push(this.targets[i]);
    }
    const snap: ApprovalSnapshot = {
      approvalId: this.approvalId,
      taskId: this.taskId,
      stepId: this.stepId,
      deviceId: this.deviceId,
      deviceName: this.deviceName,
      riskCategory: this.riskCategory,
      title: this.title,
      summary: this.summary,
      targets: targets,
      commandText: this.commandText,
      commandHash: this.commandHash,
      createdAt: this.createdAt,
      expiresAt: this.expiresAt,
      remainingSec: this.remainingSec,
      status: this.status
    };
    return snap;
  }

  static fromSnapshot(s: ApprovalSnapshot): RiskApprovalRequest {
    const req = new RiskApprovalRequest();
    req.approvalId = s.approvalId;
    req.taskId = s.taskId;
    req.stepId = s.stepId;
    req.deviceId = s.deviceId;
    req.deviceName = s.deviceName;
    req.riskCategory = s.riskCategory;
    req.title = s.title;
    req.summary = s.summary;
    req.targets = s.targets ? s.targets : [];
    req.commandText = s.commandText;
    req.commandHash = s.commandHash;
    req.createdAt = s.createdAt;
    req.expiresAt = s.expiresAt;
    req.remainingSec = typeof s.remainingSec === 'number' ? s.remainingSec : 0;
    req.status = s.status ? s.status : 'expired';
    return req;
  }
}

export interface ApprovalSnapshot {
  approvalId: string;
  taskId: string;
  stepId: string;
  deviceId: string;
  deviceName: string;
  riskCategory: ApprovalRiskCategory;
  title: string;
  summary: string;
  targets: string[];
  commandText: string;
  commandHash: string;
  createdAt: number;
  expiresAt: number;
  remainingSec: number;
  status: ApprovalStatus;
}

export interface TaskLogLine {
  ts: string;
  text: string;
  level: LogLevel;
}

@ObservedV2
export class TaskArtifact {
  @Trace artifactId: string = '';
  @Trace fileName: string = '';
  @Trace mimeType: string = 'text/markdown';
  @Trace sizeBytes: number = 0;
  @Trace isScreenshot: boolean = false;
  @Trace localPath: string = '';
  @Trace content: string = '';
  @Trace createdAt: number = 0;

  static text(name: string, mime: string, content: string): TaskArtifact {
    const a = new TaskArtifact();
    a.artifactId = `art_${Date.now().toString(36)}_${Math.floor(Math.random() * 9999)}`;
    a.fileName = name;
    a.mimeType = mime;
    a.content = content;
    a.sizeBytes = content.length;
    a.isScreenshot = false;
    a.createdAt = Date.now();
    return a;
  }

  static screenshot(name: string, content: string): TaskArtifact {
    const a = TaskArtifact.text(name, 'image/png', content);
    a.isScreenshot = true;
    return a;
  }

  toSnapshot(): ArtifactSnapshot {
    const snap: ArtifactSnapshot = {
      artifactId: this.artifactId,
      fileName: this.fileName,
      mimeType: this.mimeType,
      sizeBytes: this.sizeBytes,
      isScreenshot: this.isScreenshot,
      localPath: this.localPath,
      content: this.content,
      createdAt: this.createdAt
    };
    return snap;
  }

  static fromSnapshot(s: ArtifactSnapshot): TaskArtifact {
    const a = new TaskArtifact();
    a.artifactId = s.artifactId;
    a.fileName = s.fileName;
    a.mimeType = s.mimeType;
    a.sizeBytes = typeof s.sizeBytes === 'number' ? s.sizeBytes : 0;
    a.isScreenshot = s.isScreenshot === true;
    a.localPath = s.localPath ? s.localPath : '';
    a.content = s.content ? s.content : '';
    a.createdAt = typeof s.createdAt === 'number' ? s.createdAt : 0;
    return a;
  }
}

export interface ArtifactSnapshot {
  artifactId: string;
  fileName: string;
  mimeType: string;
  sizeBytes: number;
  isScreenshot: boolean;
  localPath: string;
  content: string;
  createdAt: number;
}

@ObservedV2
export class RemoteTask {
  @Trace taskId: string = '';
  @Trace deviceId: string = '';
  @Trace deviceName: string = '';
  @Trace title: string = '';
  @Trace prompt: string = '';
  @Trace templateId: string = '';
  @Trace status: TaskStatus = 'planning';
  @Trace progress: number = 0;
  @Trace elapsedSec: number = 0;
  @Trace steps: TaskStep[] = [];
  @Trace artifacts: TaskArtifact[] = [];
  @Trace logs: TaskLogLine[] = [];
  @Trace approval: RiskApprovalRequest | null = null;
  @Trace createdAt: number = 0;
  @Trace updatedAt: number = 0;
  @Trace reportSummary: string = '';
  @Trace isDemo: boolean = false;
  @Trace errorText: string = '';

  static create(device: PairedDevice, title: string, prompt: string, templateId: string): RemoteTask {
    const t = new RemoteTask();
    t.taskId = `task_${Date.now().toString(36)}_${Math.floor(Math.random() * 9999)}`;
    t.deviceId = device.deviceId;
    t.deviceName = device.deviceName;
    t.title = title;
    t.prompt = prompt;
    t.templateId = templateId;
    t.status = 'planning';
    t.progress = 0;
    t.createdAt = Date.now();
    t.updatedAt = Date.now();
    return t;
  }

  activeStep(): TaskStep | null {
    for (let i = 0; i < this.steps.length; i++) {
      if (this.steps[i].status === 'running' || this.steps[i].status === 'awaiting_approval') {
        return this.steps[i];
      }
    }
    return null;
  }

  isLive(): boolean {
    return this.status === 'planning' || this.status === 'awaiting_plan_confirm' ||
      this.status === 'running' || this.status === 'awaiting_risk_approval';
  }

  statusLabel(): string {
    if (this.status === 'planning') return '规划中';
    if (this.status === 'awaiting_plan_confirm') return '待确认计划';
    if (this.status === 'running') return '执行中';
    if (this.status === 'awaiting_risk_approval') return '待审批';
    if (this.status === 'completed') return '已完成';
    if (this.status === 'stopped') return '已中断';
    return '失败';
  }

  statusColorToken(): string {
    if (this.status === 'awaiting_risk_approval') return 'dot_warning';
    if (this.status === 'stopped' || this.status === 'failed') return 'dot_danger';
    if (this.status === 'completed') return 'dot_online';
    return 'text_primary';
  }

  hasArtifact(): boolean {
    return this.artifacts.length > 0;
  }

  addLog(level: LogLevel, text: string): void {
    const now = new Date();
    const ts = `${now.getHours().toString().padStart(2, '0')}:${now.getMinutes().toString().padStart(2, '0')}:${now.getSeconds().toString().padStart(2, '0')}`;
    const next: TaskLogLine[] = this.logs.slice();
    next.push({ ts: ts, text: text, level: level });
    if (next.length > 400) {
      next.shift();
    }
    this.logs = next;
    this.updatedAt = Date.now();
  }

  toSnapshot(): TaskSnapshot {
    const steps: StepSnapshot[] = [];
    for (let i = 0; i < this.steps.length; i++) {
      steps.push(this.steps[i].toSnapshot());
    }
    const artifacts: ArtifactSnapshot[] = [];
    for (let i = 0; i < this.artifacts.length; i++) {
      artifacts.push(this.artifacts[i].toSnapshot());
    }
    const logs: TaskLogLine[] = [];
    for (let i = 0; i < this.logs.length; i++) {
      logs.push({ ts: this.logs[i].ts, text: this.logs[i].text, level: this.logs[i].level });
    }
    const snap: TaskSnapshot = {
      taskId: this.taskId,
      deviceId: this.deviceId,
      deviceName: this.deviceName,
      title: this.title,
      prompt: this.prompt,
      templateId: this.templateId,
      status: this.status,
      progress: this.progress,
      elapsedSec: this.elapsedSec,
      steps: steps,
      artifacts: artifacts,
      logs: logs,
      approval: this.approval ? this.approval.toSnapshot() : null,
      createdAt: this.createdAt,
      updatedAt: this.updatedAt,
      reportSummary: this.reportSummary,
      isDemo: this.isDemo,
      errorText: this.errorText
    };
    return snap;
  }

  static fromSnapshot(s: TaskSnapshot): RemoteTask {
    const t = new RemoteTask();
    t.taskId = s.taskId;
    t.deviceId = s.deviceId;
    t.deviceName = s.deviceName;
    t.title = s.title;
    t.prompt = s.prompt;
    t.templateId = s.templateId;
    t.status = s.status ? s.status : 'failed';
    t.progress = typeof s.progress === 'number' ? s.progress : 0;
    t.elapsedSec = typeof s.elapsedSec === 'number' ? s.elapsedSec : 0;
    const stepSnaps: StepSnapshot[] = s.steps ? s.steps : [];
    const steps: TaskStep[] = [];
    for (let i = 0; i < stepSnaps.length; i++) {
      steps.push(TaskStep.fromSnapshot(stepSnaps[i]));
    }
    t.steps = steps;
    const artifactSnaps: ArtifactSnapshot[] = s.artifacts ? s.artifacts : [];
    const artifacts: TaskArtifact[] = [];
    for (let i = 0; i < artifactSnaps.length; i++) {
      artifacts.push(TaskArtifact.fromSnapshot(artifactSnaps[i]));
    }
    t.artifacts = artifacts;
    const logSnaps: TaskLogLine[] = s.logs ? s.logs : [];
    const logs: TaskLogLine[] = [];
    for (let i = 0; i < logSnaps.length; i++) {
      logs.push({ ts: logSnaps[i].ts, text: logSnaps[i].text, level: logSnaps[i].level });
    }
    t.logs = logs;
    t.approval = s.approval ? RiskApprovalRequest.fromSnapshot(s.approval) : null;
    t.createdAt = typeof s.createdAt === 'number' ? s.createdAt : 0;
    t.updatedAt = typeof s.updatedAt === 'number' ? s.updatedAt : 0;
    t.reportSummary = s.reportSummary ? s.reportSummary : '';
    t.isDemo = s.isDemo === true;
    t.errorText = s.errorText ? s.errorText : '';
    return t;
  }
}

export interface TaskSnapshot {
  taskId: string;
  deviceId: string;
  deviceName: string;
  title: string;
  prompt: string;
  templateId: string;
  status: TaskStatus;
  progress: number;
  elapsedSec: number;
  steps: StepSnapshot[];
  artifacts: ArtifactSnapshot[];
  logs: TaskLogLine[];
  approval: ApprovalSnapshot | null;
  createdAt: number;
  updatedAt: number;
  reportSummary: string;
  isDemo: boolean;
  errorText: string;
}

@ObservedV2
export class McpTool {
  @Trace id: string = '';
  @Trace name: string = '';
  @Trace detail: string = '';
  @Trace permission: string = '只读';
  @Trace riskNote: string = '';
  @Trace enabled: boolean = false;
  @Trace builtin: boolean = true;

  static create(id: string, name: string, detail: string, permission: string, risk: string,
    enabled: boolean): McpTool {
    const t = new McpTool();
    t.id = id;
    t.name = name;
    t.detail = detail;
    t.permission = permission;
    t.riskNote = risk;
    t.enabled = enabled;
    return t;
  }

  toSnapshot(): McpSnapshot {
    const snap: McpSnapshot = {
      id: this.id,
      name: this.name,
      detail: this.detail,
      permission: this.permission,
      riskNote: this.riskNote,
      enabled: this.enabled,
      builtin: this.builtin
    };
    return snap;
  }

  static fromSnapshot(s: McpSnapshot): McpTool {
    const t = new McpTool();
    t.id = s.id;
    t.name = s.name;
    t.detail = s.detail;
    t.permission = s.permission;
    t.riskNote = s.riskNote;
    t.enabled = s.enabled === true;
    t.builtin = s.builtin !== false;
    return t;
  }
}

export interface McpSnapshot {
  id: string;
  name: string;
  detail: string;
  permission: string;
  riskNote: string;
  enabled: boolean;
  builtin: boolean;
}

export interface WorkflowStepBlueprint {
  title: string;
  toolName: string;
  riskLevel: RiskLevel;
  plannedMs: number;
  doneMetric: string;
  logText: string;
  logLevel: LogLevel;
  targets: string[];
  commandText: string;
}

export interface WorkflowTemplate {
  id: string;
  title: string;
  subtitle: string;
  scope: string;
  riskLevel: RiskLevel;
  highRisk: boolean;
  promptHint: string;
  commandPreview: string;
  artifactFileName: string;
  artifactMime: string;
  screenshot: boolean;
  steps: WorkflowStepBlueprint[];
}

export interface ModelEngineOption {
  id: ModelEngineId;
  name: string;
  subtitle: string;
  providerMode: ModelProviderMode;
  defaultBaseUrl: string;
  defaultModelId: string;
  requiresKey: boolean;
  keyHint: string;
}

@ObservedV2
export class AppSettings {
  @Trace themeMode: ThemeMode = 'system';
  @Trace privacyAccepted: boolean = false;
  @Trace liveViewEnabled: boolean = true;
  @Trace bioAuthRequired: boolean = true;
  @Trace autoApproveLowRisk: boolean = false;
  @Trace modelEngine: ModelEngineId = 'deepseek';
  @Trace modelProviderMode: ModelProviderMode = 'byok';
  @Trace modelBaseUrl: string = 'https://api.deepseek.com/v1';
  @Trace modelId: string = 'deepseek-chat';
  /** 仅保存 HUKS 加密后的密文，明文 Key 绝不落盘 */
  @Trace modelApiKeyCipher: string = '';
  @Trace proTier: ProTier = 'free';
  @Trace proExpireAt: number = 0;
  @Trace dailyTaskDate: string = '';
  @Trace dailyTaskCount: number = 0;
  @Trace defaultDeviceId: string = '';
  @Trace lastBackupAt: number = 0;
  @Trace demoSeeded: boolean = false;

  toSnapshot(): AppSettingsSnapshot {
    const snap: AppSettingsSnapshot = {
      themeMode: this.themeMode,
      privacyAccepted: this.privacyAccepted,
      liveViewEnabled: this.liveViewEnabled,
      bioAuthRequired: this.bioAuthRequired,
      autoApproveLowRisk: this.autoApproveLowRisk,
      modelEngine: this.modelEngine,
      modelProviderMode: this.modelProviderMode,
      modelBaseUrl: this.modelBaseUrl,
      modelId: this.modelId,
      modelApiKeyCipher: this.modelApiKeyCipher,
      proTier: this.proTier,
      proExpireAt: this.proExpireAt,
      dailyTaskDate: this.dailyTaskDate,
      dailyTaskCount: this.dailyTaskCount,
      defaultDeviceId: this.defaultDeviceId,
      lastBackupAt: this.lastBackupAt,
      demoSeeded: this.demoSeeded
    };
    return snap;
  }

  static fromSnapshot(s: AppSettingsSnapshot): AppSettings {
    const st = new AppSettings();
    st.themeMode = s.themeMode ? s.themeMode : 'system';
    st.privacyAccepted = s.privacyAccepted === true;
    st.liveViewEnabled = s.liveViewEnabled !== false;
    st.bioAuthRequired = s.bioAuthRequired !== false;
    st.autoApproveLowRisk = s.autoApproveLowRisk === true;
    st.modelEngine = s.modelEngine ? s.modelEngine : 'deepseek';
    st.modelProviderMode = s.modelProviderMode ? s.modelProviderMode : 'byok';
    st.modelBaseUrl = s.modelBaseUrl ? s.modelBaseUrl : 'https://api.deepseek.com/v1';
    st.modelId = s.modelId ? s.modelId : 'deepseek-chat';
    st.modelApiKeyCipher = s.modelApiKeyCipher ? s.modelApiKeyCipher : '';
    st.proTier = s.proTier ? s.proTier : 'free';
    st.proExpireAt = s.proExpireAt;
    st.dailyTaskDate = s.dailyTaskDate ? s.dailyTaskDate : '';
    st.dailyTaskCount = s.dailyTaskCount;
    st.defaultDeviceId = s.defaultDeviceId ? s.defaultDeviceId : '';
    st.lastBackupAt = s.lastBackupAt;
    st.demoSeeded = s.demoSeeded;
    return st;
  }
}

export interface AppSettingsSnapshot {
  themeMode: ThemeMode;
  privacyAccepted: boolean;
  liveViewEnabled: boolean;
  bioAuthRequired: boolean;
  autoApproveLowRisk: boolean;
  modelEngine: ModelEngineId;
  modelProviderMode: ModelProviderMode;
  modelBaseUrl: string;
  modelId: string;
  modelApiKeyCipher: string;
  proTier: ProTier;
  proExpireAt: number;
  dailyTaskDate: string;
  dailyTaskCount: number;
  defaultDeviceId: string;
  lastBackupAt: number;
  demoSeeded: boolean;
}

export class AuditRecord {
  id: string = '';
  ts: number = 0;
  category: AuditCategory = 'execute';
  title: string = '';
  detail: string = '';
  risk: RiskLevel = 'L1_LOW';
  deviceName: string = '';
  hash: string = '';
  prevHash: string = '';

  static create(category: AuditCategory, title: string, detail: string, risk: RiskLevel,
    deviceName: string, hash: string, prevHash: string): AuditRecord {
    const r = new AuditRecord();
    r.id = `log_${Date.now().toString(36)}_${Math.floor(Math.random() * 9999)}`;
    r.ts = Date.now();
    r.category = category;
    r.title = title;
    r.detail = detail;
    r.risk = risk;
    r.deviceName = deviceName;
    r.hash = hash;
    r.prevHash = prevHash;
    return r;
  }

  categoryLabel(): string {
    if (this.category === 'plan') return '计划';
    if (this.category === 'execute') return '执行';
    if (this.category === 'approval') return '审批';
    if (this.category === 'kill') return '急停';
    if (this.category === 'pair') return '配对';
    if (this.category === 'security') return '安全';
    if (this.category === 'mcp') return 'MCP';
    if (this.category === 'settings') return '设置';
    if (this.category === 'pro') return '会员';
    return '产物';
  }

  toSnapshot(): AuditSnapshot {
    const snap: AuditSnapshot = {
      id: this.id,
      ts: this.ts,
      category: this.category,
      title: this.title,
      detail: this.detail,
      risk: this.risk,
      deviceName: this.deviceName,
      hash: this.hash,
      prevHash: this.prevHash
    };
    return snap;
  }

  static fromSnapshot(s: AuditSnapshot): AuditRecord {
    const r = new AuditRecord();
    r.id = s.id;
    r.ts = s.ts;
    r.category = s.category;
    r.title = s.title;
    r.detail = s.detail;
    r.risk = s.risk;
    r.deviceName = s.deviceName;
    r.hash = s.hash;
    r.prevHash = s.prevHash;
    return r;
  }
}

export interface AuditSnapshot {
  id: string;
  ts: number;
  category: AuditCategory;
  title: string;
  detail: string;
  risk: RiskLevel;
  deviceName: string;
  hash: string;
  prevHash: string;
}

export interface TaskDetailParams {
  taskId?: string;
  focusApproval?: boolean;
}

export interface LegalDocParams {
  docType: string;
}

export interface PairingParams {
  from?: string;
}

export interface WidgetSnapshot {
  deviceName: string;
  deviceStatus: string;
  taskTitle: string;
  progress: number;
  statusText: string;
  quick1: string;
  quick2: string;
  quick3: string;
  updatedAt: number;
}

export interface DispatchResult {
  ok: boolean;
  message: string;
  quotaExceeded: boolean;
  task: RemoteTask | null;
}

export function riskLabelOf(level: RiskLevel): string {
  if (level === 'L3_HIGH') return '高危';
  if (level === 'L2_MEDIUM') return '中风险';
  return '低风险';
}

export function riskCategoryLabel(category: ApprovalRiskCategory): string {
  if (category === 'file_delete') return '文件删除';
  if (category === 'shell_exec') return '命令执行';
  if (category === 'external_send') return '数据外发';
  return '系统修改';
}
