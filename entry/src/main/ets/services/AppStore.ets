import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, BreakpointType } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import { findEngine } from '../common/ModelCatalog';
import {
  AppSettings,
  AppSettingsSnapshot,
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
  TaskStep,
  ThemeMode,
  WorkflowTemplate
} from '../common/Types';
import { findWorkflow, WORKFLOW_CATALOG } from '../common/WorkflowCatalog';
import { AgentEngine, AgentHost } from './AgentEngine';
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
 * 页面只读 store，动作经过 store 的方法进入 AgentEngine；不要让页面直接改 model。
 */
@ObservedV2
export class AppStore implements AgentHost {
  private static instance: AppStore | null = null;

  private db: RemoteDatabase = new RemoteDatabase();
  private context: common.UIAbilityContext | null = null;
  private engineInstance: AgentEngine | null = null;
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

  private engine(): AgentEngine {
    if (this.engineInstance === null) {
      this.engineInstance = new AgentEngine(this);
    }
    return this.engineInstance;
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
      if (this.privacyAccepted) {
        await this.seedDemoIfNeeded();
        this.currentDeviceId = this.pickDefaultDeviceId();
      }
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
  }

  async acceptPrivacyPolicy(): Promise<void> {
    this.privacyAccepted = true;
    this.settings.privacyAccepted = true;
    await this.seedDemoIfNeeded();
    this.currentDeviceId = this.pickDefaultDeviceId();
    await this.db.saveSettings(this.settings);
    this.publishWidget();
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

  // ------------------------------------------------------------ AgentHost

  hostDevice(): PairedDevice | null {
    return this.currentDevice();
  }

  hostSettings(): AppSettings {
    return this.settings;
  }

  hostIsPro(): boolean {
    return this.isPro;
  }

  hostTask(): RemoteTask | null {
    return this.task;
  }

  hostSetTask(task: RemoteTask | null): void {
    this.task = task;
  }

  hostPersistTask(task: RemoteTask): void {
    this.db.saveTask(task).catch((e: Error) => {
      hilog.warn(0x0001, TAG, 'persist task failed: %{public}s', e.message);
    });
    if (!task.isLive()) {
      this.upsertHistory(task);
    }
  }

  hostAddAudit(category: AuditCategory, title: string, detail: string, risk: RiskLevel): void {
    this.addAudit(category, title, detail, risk);
  }

  hostNotifyApproval(): void {
    this.notifyApproval();
  }

  hostSyncLiveView(task: RemoteTask): void {
    this.syncLiveView(task);
  }

  hostPublishWidget(): void {
    this.publishWidget();
  }

  hostConsumeQuota(): void {
    // 只有免费用户的官方托管模型才计入每日额度；BYOK / Ollama / Pro 不占额度
    if (this.settings.modelProviderMode !== 'official' || this.isPro) return;
    const today = Formatters.dateKey(Date.now());
    if (this.settings.dailyTaskDate !== today) {
      this.settings.dailyTaskDate = today;
      this.settings.dailyTaskCount = 0;
    }
    this.settings.dailyTaskCount += 1;
    this.saveSettingsSoon();
  }

  hostPrepareArtifact(artifact: TaskArtifact): void {
    this.prepareArtifact(artifact);
  }

  // ------------------------------------------------------------ dispatch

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
      return { ok: false, message: '请先扫码配对一台电脑', quotaExceeded: false, task: null };
    }
    if (!device.isOnline()) {
      return { ok: false, message: '当前电脑离线，请切换设备', quotaExceeded: false, task: null };
    }
    if (this.task !== null && this.task.isLive()) {
      return { ok: false, message: '当前任务尚未结束，可先急停或等待完成', quotaExceeded: false, task: null };
    }
    const task = this.engine().dispatch(prompt, templateId);
    if (task === null) {
      return { ok: false, message: '任务下发失败，请重试', quotaExceeded: false, task: null };
    }
    if (task.errorText === 'QUOTA_EXCEEDED') {
      return {
        ok: false,
        message: `今日 ${AppConstants.FREE_DAILY_TASKS} 次免费额度已用完，可在「设置 > 随手派 Pro」升级`,
        quotaExceeded: true,
        task: null
      };
    }
    return { ok: true, message: '执行计划已生成', quotaExceeded: false, task: task };
  }

  confirmPlan(taskId: string): boolean {
    return this.engine().confirmPlan(taskId);
  }

  cancelPlan(): void {
    this.engine().cancelPlan();
  }

  approveApproval(approvalId: string): boolean {
    return this.engine().approveApproval(approvalId);
  }

  skipApproval(approvalId: string): boolean {
    return this.engine().skipApproval(approvalId);
  }

  checkApprovalExpiry(): boolean {
    return this.engine().expireApprovalIfNeeded();
  }

  abortTask(): boolean {
    return this.engine().abortTask();
  }

  requestSnapshot(): TaskArtifact | null {
    return this.engine().requestSnapshot();
  }

  clearCurrentTask(): void {
    this.engine().clearCurrent();
    LiveViewService.stopAll().catch(() => {});
  }

  engineReset(): void {
    this.engine().reset();
  }

  findTask(taskId: string): RemoteTask | null {
    if (this.task !== null && this.task.taskId === taskId) return this.task;
    for (let i = 0; i < this.history.length; i++) {
      if (this.history[i].taskId === taskId) return this.history[i];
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

  pairDevice(parsed: ParsedPairing): PairOutcome {
    if (!parsed.valid) {
      return { ok: false, message: parsed.message, device: null, limitReached: false };
    }
    const realDevices: PairedDevice[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      if (!this.devices[i].isDemo) realDevices.push(this.devices[i]);
    }
    if (realDevices.length >= this.deviceLimit()) {
      return {
        ok: false,
        message: this.isPro ? `Pro 版最多绑定 ${AppConstants.PRO_DEVICE_LIMIT} 台电脑，可先吊销不用的设备` :
          `免费版最多绑定 ${AppConstants.FREE_DEVICE_LIMIT} 台电脑，升级 Pro 可绑定 ${AppConstants.PRO_DEVICE_LIMIT} 台`,
        device: null,
        limitReached: true
      };
    }
    const device = PairedDevice.create(
      parsed.deviceName,
      parsed.platform,
      parsed.lanHint ? 'lan_direct' : 'cloud_relay',
      parsed.lanHint ? 12 : 48,
      PairingService.defaultDirs(parsed.platform),
      false
    );
    if (parsed.deviceId) device.deviceId = parsed.deviceId;
    if (parsed.publicKeyFingerprint) device.publicKeyFingerprint = parsed.publicKeyFingerprint;
    device.pairedAt = Date.now();
    const next: PairedDevice[] = [];
    // 首次真实配对：演示占位设备自动退场，避免免费版额度被占满；
    // 同一 deviceId 重新扫码时按“替换”处理，避免内存与 RDB 主键分叉
    for (let i = 0; i < this.devices.length; i++) {
      if (!this.devices[i].isDemo && this.devices[i].deviceId !== device.deviceId) {
        next.push(this.devices[i]);
      }
    }
    device.isDefault = next.length === 0;
    next.push(device);
    for (let i = 0; i < next.length; i++) {
      next[i].isDefault = next[i].deviceId === device.deviceId;
    }
    this.devices = next;
    this.currentDeviceId = device.deviceId;
    this.settings.defaultDeviceId = device.deviceId;
    this.db.saveDevices(this.devices).catch(() => {});
    this.saveSettingsSoon();
    this.addAudit('pair', '完成端到端加密配对', `${device.deviceName} · SAS ${PairingService.sasDisplay(parsed.sas)}`,
      'L1_LOW');
    this.publishWidget();
    return { ok: true, message: `已绑定 ${device.deviceName}`, device: device, limitReached: false };
  }

  revokeDevice(deviceId: string): void {
    const device = this.findDevice(deviceId);
    if (device === null) return;
    if (this.task !== null && this.task.deviceId === deviceId && this.task.isLive()) {
      this.engine().abortTask();
    }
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
    this.addAudit('pair', '吊销设备证书', `${device.deviceName} · ${Formatters.shortHash(device.publicKeyFingerprint)}`,
      'L2_MEDIUM');
    this.publishWidget();
  }

  isDemoMode(): boolean {
    if (this.devices.length === 0) return false;
    for (let i = 0; i < this.devices.length; i++) {
      if (!this.devices[i].isDemo) return false;
    }
    return true;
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

  private prepareArtifact(artifact: TaskArtifact): void {
    if (this.context === null) return;
    try {
      const dir = `${this.context.cacheDir}/artifacts`;
      try {
        fs.mkdirSync(dir);
      } catch (_e) {
        // 目录已存在
      }
      // 文件名可能在不同任务/模板间复用，落盘必须带 artifactId 防止互相覆盖
      const path = `${dir}/${artifact.artifactId}_${artifact.fileName}`;
      const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      if (artifact.isScreenshot) {
        const raw = this.context.resourceManager.getRawFileContentSync('demo/desktop_snap.png');
        fs.writeSync(file.fd, raw.buffer);
      } else {
        fs.writeSync(file.fd, artifact.content);
      }
      fs.closeSync(file);
      const stat = fs.statSync(path);
      artifact.localPath = path;
      artifact.sizeBytes = stat.size;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'prepare artifact failed: %{public}s', JSON.stringify(e));
    }
  }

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
    this.addAudit('security', '导出加密配置备份', '配置 + 设备证书 + MCP 开关（HUKS 加密）', 'L2_MEDIUM');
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
    // 防止下次启动自动灌回演示数据；用户可手动「恢复演示数据」
    this.settings.demoSeeded = true;
    this.settings.privacyAccepted = false;
    this.privacyAccepted = false;
    await this.db.saveSettings(this.settings);
    ThemeManager.applyMode('system');
    if (this.context !== null) {
      WidgetPublisher.push(this.context, WidgetPublisher.emptySnapshot()).catch(() => {});
    }
  }

  async restoreDemo(): Promise<void> {
    if (this.devices.length === 0) {
      await this.createDemoDevices();
    }
    if (this.history.length === 0) {
      await this.createDemoHistory();
    }
    this.currentDeviceId = this.pickDefaultDeviceId();
    this.settings.demoSeeded = true;
    this.settings.privacyAccepted = true;
    this.privacyAccepted = true;
    await this.db.saveSettings(this.settings);
    this.publishWidget();
  }

  private async seedDemoIfNeeded(): Promise<void> {
    if (this.devices.length > 0) {
      if (!this.settings.demoSeeded) {
        this.settings.demoSeeded = true;
        await this.db.saveSettings(this.settings);
      }
      return;
    }
    if (this.settings.demoSeeded) return;
    await this.createDemoDevices();
    await this.createDemoHistory();
    this.settings.demoSeeded = true;
    await this.db.saveSettings(this.settings);
    hilog.info(0x0001, TAG, 'demo data seeded');
  }

  private async createDemoDevices(): Promise<void> {
    const mac = PairedDevice.create('Mac Studio', 'macos', 'lan_direct', 12,
      [
        { path: '~/Downloads', permission: 'read_write' },
        { path: '~/Work', permission: 'read_write' }
      ], true);
    mac.isDefault = true;
    const mate = PairedDevice.create('MateBook Pro', 'harmony_pc', 'cloud_relay', 46,
      [{ path: '~/Projects', permission: 'read_write' }], true);
    const win = PairedDevice.create('Win 工作站', 'windows', 'offline', 0,
      [{ path: 'D:\\Workspace', permission: 'read_only' }], true);
    this.devices = [mac, mate, win];
    this.currentDeviceId = mac.deviceId;
    this.settings.defaultDeviceId = mac.deviceId;
    await this.db.saveDevices(this.devices);
    await this.appendAudit('pair', '演示设备已加载', 'Mac Studio · MateBook Pro · Win 工作站（占位）', 'L1_LOW',
      Date.now() - 3 * 3600 * 1000);
  }

  private async createDemoHistory(): Promise<void> {
    const template = findWorkflow('clean');
    if (template === null) return;
    const device = this.devices.length > 0 ? this.devices[0] : null;
    if (device === null) return;
    const task = RemoteTask.create(device, '清理下载目录', '清理下载目录，归档旧安装包', 'clean');
    task.status = 'completed';
    task.progress = 100;
    task.elapsedSec = 42;
    task.isDemo = true;
    task.createdAt = Date.now() - 2 * 3600 * 1000;
    task.updatedAt = Date.now() - 110 * 60 * 1000;
    const steps: TaskStep[] = [];
    for (let i = 0; i < template.steps.length; i++) {
      const bp = template.steps[i];
      const step = TaskStep.create(i, bp.title, bp.toolName, bp.riskLevel);
      step.status = 'done';
      step.metric = bp.doneMetric;
      step.doneMetric = bp.doneMetric;
      step.plannedMs = bp.plannedMs;
      step.durationMs = bp.plannedMs;
      step.logText = bp.logText;
      step.logLevel = bp.logLevel;
      step.targets = bp.targets;
      step.commandText = bp.commandText;
      steps.push(step);
    }
    task.steps = steps;
    const approval = RiskApprovalRequest.create(task.taskId, steps[2], device, 'file_delete');
    approval.status = 'approved';
    approval.remainingSec = 0;
    approval.createdAt = task.createdAt + 8000;
    approval.expiresAt = approval.createdAt + 180000;
    task.approval = approval;
    task.addLog('info', '已建立 E2EE 会话 · AES-256-GCM');
    task.addLog('info', 'Planner 生成 4 步计划 · 沙箱 ~/Downloads(RW) / ~/Work(RW)');
    task.addLog('ok', '归档 64 个文件 → Docs/ Media/ Archives/');
    task.addLog('warn', '高危操作挂起：移除 12 个旧安装包 · 等待手机端审批');
    task.addLog('ok', 'UserAuth 生物校验通过 · 已签发一次性审批凭证');
    task.addLog('ok', 'Moved 12 packages to System Trash · Freed 1.84 GB');
    task.addLog('ok', '任务完成 · 1 个产物已加密回传');
    task.createdAt = Date.now() - 2 * 3600 * 1000;
    task.updatedAt = Date.now() - 110 * 60 * 1000;
    const content = '# 清理下载目录\n\n' +
      '- 电脑：Mac Studio\n' +
      '- 归档文件：64 项（Docs / Media / Archives）\n' +
      '- 移入回收站：12 项旧安装包\n' +
      '- 释放空间：1.84 GB\n' +
      '- 高风险审批：已触发 · 生物验证通过\n\n' +
      '---\n审批凭证：一次性 · 生物验证通过\n审计记录：本地 SHA-256 哈希链 · DEMO-TASK\n';
    task.reportSummary = content;
    const artifact = TaskArtifact.text('summary_1128.md', 'text/markdown', content);
    this.prepareArtifact(artifact);
    task.artifacts = [artifact];
    const next: RemoteTask[] = [task];
    for (let i = 0; i < this.history.length; i++) next.push(this.history[i]);
    this.history = next;
    await this.db.saveTask(task);
    await this.appendAudit('execute', '远程任务完成', '清理下载目录 · 移入回收站 12 项 · 释放 1.84 GB', 'L1_LOW',
      task.updatedAt);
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
