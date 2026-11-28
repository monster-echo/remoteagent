import { AppConstants } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import {
  AppSettings,
  AuditCategory,
  PairedDevice,
  RemoteTask,
  RiskApprovalRequest,
  RiskLevel,
  TaskArtifact,
  TaskStep,
  WorkflowStepBlueprint
} from '../common/Types';
import {
  buildCustomSteps,
  findWorkflow,
  inferWorkflowId
} from '../common/WorkflowCatalog';

/**
 * AppStore 与执行引擎之间的最小契约。
 *
 * 引擎不直接依赖 AppStore 单例，避免「Store → Engine → Store」循环导入；
 * 所有需要落库、发实况窗、推卡片的动作都由宿主实现。
 */
export interface AgentHost {
  hostDevice(): PairedDevice | null;
  hostSettings(): AppSettings;
  hostIsPro(): boolean;
  hostTask(): RemoteTask | null;
  hostSetTask(task: RemoteTask | null): void;
  hostPersistTask(task: RemoteTask): void;
  hostAddAudit(category: AuditCategory, title: string, detail: string, risk: RiskLevel): void;
  hostNotifyApproval(): void;
  hostSyncLiveView(task: RemoteTask): void;
  hostPublishWidget(): void;
  hostConsumeQuota(): void;
  hostPrepareArtifact(artifact: TaskArtifact): void;
}

/**
 * 端侧任务执行引擎（演示/离线模式）。
 *
 * 职责与电脑端 remoteagentd 的 Planner + PolicyGuard 对齐：
 * 1. 生成 Plan → 手机确认 → 逐步执行；
 * 2. 命中 L3 高危步骤时挂起，等待主控端一次性审批凭证；
 * 3. 全局急停会立刻终止后续步骤并保留审计日志；
 * 4. 每一步的状态、进度、产物都会同步给实况窗、服务卡片与任务详情页。
 *
 * 真正接入守护进程时，只需把 runStep 的 setTimeout 换成协议事件回放。
 */
export class AgentEngine {
  private host: AgentHost;
  private timers: number[] = [];
  private elapsedTimer: number = -1;
  private approvalTimer: number = -1;
  private runToken: number = 0;

  constructor(host: AgentHost) {
    this.host = host;
  }

  // ---------------------------------------------------------------- dispatch

  dispatch(prompt: string, templateId: string): RemoteTask | null {
    const device = this.host.hostDevice();
    const settings = this.host.hostSettings();
    const current = this.host.hostTask();
    if (current !== null && current.isLive()) {
      return null;
    }
    if (device === null || !device.isOnline()) {
      return null;
    }
    if (settings.modelProviderMode === 'official' && !this.host.hostIsPro()) {
      const today = Formatters.dateKey(Date.now());
      const used = settings.dailyTaskDate === today ? settings.dailyTaskCount : 0;
      if (used >= AppConstants.FREE_DAILY_TASKS) {
        const quotaTask = RemoteTask.create(device, '今日免费额度已用完', prompt, 'quota');
        quotaTask.status = 'failed';
        quotaTask.errorText = 'QUOTA_EXCEEDED';
        return quotaTask;
      }
    }

    let workflowId = templateId;
    if (!workflowId || workflowId === 'custom') {
      workflowId = inferWorkflowId(prompt);
    }
    let template = findWorkflow(workflowId);
    let steps: WorkflowStepBlueprint[] = [];
    if (template === null) {
      workflowId = 'custom';
      steps = buildCustomSteps(prompt);
    } else {
      steps = template.steps;
    }
    let title = '远程任务';
    if (template !== null) {
      if (prompt.trim().length === 0 || prompt === template.promptHint) {
        title = template.title;
      } else {
        title = Formatters.truncate(prompt.trim(), 18);
      }
    } else if (prompt.trim().length > 0) {
      title = Formatters.truncate(prompt.trim(), 18);
    }
    const task = RemoteTask.create(device, title, prompt, workflowId);
    task.status = 'awaiting_plan_confirm';
    task.progress = 4;
    const taskSteps: TaskStep[] = [];
    for (let i = 0; i < steps.length; i++) {
      const blueprint = steps[i];
      const step = TaskStep.create(i, blueprint.title, blueprint.toolName, blueprint.riskLevel);
      step.plannedMs = blueprint.plannedMs;
      step.doneMetric = blueprint.doneMetric;
      step.logText = blueprint.logText;
      step.logLevel = blueprint.logLevel;
      step.targets = blueprint.targets;
      step.commandText = blueprint.commandText;
      if (blueprint.riskLevel === 'L3_HIGH') {
        step.summary = `电脑端将执行高危操作：${blueprint.title}`;
      } else {
        step.summary = blueprint.logText;
      }
      taskSteps.push(step);
    }
    task.steps = taskSteps;
    task.addLog('info', `已建立 E2EE 会话 · ${AppConstants.E2EE_CIPHER}`);
    task.addLog('info', `Planner 生成 ${taskSteps.length} 步计划 · 沙箱 ${this.sandboxSummary(device)}`);
    task.addLog('muted', this.planCommand(task));

    this.runToken += 1;
    this.stopElapsed();
    this.clearApprovalTimer();
    this.clearPendingTimers();
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('plan', '生成远程任务计划', `${task.title} · ${task.steps.length} 步`, 'L1_LOW');
    this.host.hostPublishWidget();
    if (settings.autoApproveLowRisk && !this.hasHighRisk(task)) {
      this.confirmPlan(task.taskId);
    }
    return task;
  }

  private hasHighRisk(task: RemoteTask): boolean {
    for (let i = 0; i < task.steps.length; i++) {
      if (task.steps[i].riskLevel === 'L3_HIGH') return true;
    }
    return false;
  }

  private sandboxSummary(device: PairedDevice): string {
    if (device.sandboxDirs.length === 0) return '未授权目录';
    let text = '';
    for (let i = 0; i < device.sandboxDirs.length; i++) {
      if (i > 0) text += ' / ';
      text += `${device.sandboxDirs[i].path}(${device.sandboxDirs[i].permission === 'read_only' ? 'RO' : 'RW'})`;
    }
    return text;
  }

  private planCommand(task: RemoteTask): string {
    const template = findWorkflow(task.templateId);
    if (template !== null) return `$ ${template.commandPreview.replace(/\n/g, '\n$ ')}`;
    return `$ planner.plan "${Formatters.truncate(task.prompt, 48)}"`;
  }

  // ---------------------------------------------------------------- confirm

  confirmPlan(taskId: string): boolean {
    const task = this.host.hostTask();
    if (task === null || task.taskId !== taskId || task.status !== 'awaiting_plan_confirm') return false;
    task.status = 'running';
    task.progress = 8;
    task.addLog('ok', '计划已批准 · 电脑端在本地沙箱内开始执行');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('execute', '批准执行计划', task.title, 'L1_LOW');
    this.host.hostConsumeQuota();
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
    this.startElapsed();
    this.runStep(task, 0);
    return true;
  }

  cancelPlan(): void {
    const task = this.host.hostTask();
    if (task === null || task.status !== 'awaiting_plan_confirm') return;
    task.status = 'stopped';
    task.addLog('muted', '用户取消了本次计划，未向电脑端发送任何执行指令');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('kill', '取消任务计划', task.title, 'L1_LOW');
    this.host.hostPublishWidget();
  }

  // ---------------------------------------------------------------- execute

  private runStep(task: RemoteTask, index: number): void {
    if (this.host.hostTask() !== task || task.status !== 'running' || index >= task.steps.length) {
      return;
    }
    const token = this.runToken;
    const step = task.steps[index];
    step.status = 'running';
    task.progress = Math.min(96, Math.round((index / task.steps.length) * 100) + 4);
    task.addLog('info', `执行 ${index + 1}/${task.steps.length} · ${step.title}`);
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();

    if (step.riskLevel === 'L3_HIGH' &&
      (task.approval === null || task.approval.stepId !== step.stepId || task.approval.status !== 'approved')) {
      this.createApproval(task, step);
      return;
    }
    const wait = step.plannedMs > 0 ? step.plannedMs : 800;
    const t = setTimeout(() => {
      if (token !== this.runToken) return;
      this.finishStep(task, index);
    }, wait);
    this.timers.push(t);
  }

  private finishStep(task: RemoteTask, index: number): void {
    if (this.host.hostTask() !== task) return;
    const step = task.steps[index];
    if (step.status !== 'running') return;
    const token = this.runToken;
    step.status = 'done';
    step.metric = step.doneMetric;
    step.durationMs = step.plannedMs;
    task.progress = index + 1 >= task.steps.length ? 100 : Math.min(96, Math.round(((index + 1) / task.steps.length) * 100));
    task.addLog(step.logLevel, step.logText);
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
    if (index + 1 >= task.steps.length) {
      this.completeTask(task);
      return;
    }
    const t = setTimeout(() => {
      if (token !== this.runToken) return;
      this.runStep(task, index + 1);
    }, 220);
    this.timers.push(t);
  }

  // ---------------------------------------------------------------- approval

  private approvalCategory(task: RemoteTask): 'file_delete' | 'shell_exec' | 'external_send' | 'system_modify' {
    const cmd = task.templateId;
    if (cmd === 'clean') return 'file_delete';
    if (cmd === 'build') return 'shell_exec';
    if (cmd === 'mail') return 'external_send';
    return 'system_modify';
  }

  private createApproval(task: RemoteTask, step: TaskStep): void {
    const device = this.host.hostDevice();
    if (device === null) return;
    const request = RiskApprovalRequest.create(task.taskId, step, device, this.approvalCategory(task));
    request.remainingSec = AppConstants.APPROVAL_TTL_SEC;
    step.status = 'awaiting_approval';
    task.status = 'awaiting_risk_approval';
    task.approval = request;
    task.progress = Math.max(task.progress, 12);
    task.addLog('warn', `高危操作挂起：${step.title} · 等待手机端审批`);
    task.addLog('warn', '已生成一次性审批请求（180s 内有效，超时自动拒绝）');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('approval', '高危操作待审批', `${task.title} · ${step.title}`, 'L3_HIGH');
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
    this.host.hostNotifyApproval();
    this.startApprovalCountdown(task, request);
  }

  private startApprovalCountdown(task: RemoteTask, request: RiskApprovalRequest): void {
    this.clearApprovalTimer();
    this.approvalTimer = setInterval(() => {
      if (this.host.hostTask() !== task || task.approval !== request || request.status !== 'pending') {
        this.clearApprovalTimer();
        return;
      }
      request.remainingSec = Math.max(0, request.remainingSec - 1);
      if (request.remainingSec <= 0) {
        this.rejectApproval(request.approvalId, 'expired');
      }
    }, 1000);
  }

  approveApproval(approvalId: string): boolean {
    const task = this.host.hostTask();
    if (task === null || task.approval === null || task.approval.approvalId !== approvalId) return false;
    const request = task.approval;
    if (request.status !== 'pending') return false;
    if (request.isExpired()) {
      this.rejectApproval(approvalId, 'expired');
      return false;
    }
    let step: TaskStep | null = null;
    for (let i = 0; i < task.steps.length; i++) {
      if (task.steps[i].stepId === request.stepId) step = task.steps[i];
    }
    if (step === null) return false;
    const expectedHash = RiskApprovalRequest.digest(task.taskId, step.stepId, step.commandText, step.targets);
    if (request.commandHash !== expectedHash) {
      task.addLog('danger', '审批载荷摘要校验失败，已拒绝执行');
      this.host.hostAddAudit('approval', '审批载荷校验失败', `${task.title} · ${step.title}`, 'L3_HIGH');
      this.rejectApproval(request.approvalId, 'skipped');
      return false;
    }
    this.clearApprovalTimer();
    request.status = 'approved';
    task.status = 'running';
    step.status = 'running';
    const token = PairedDevice.fingerprint(`${request.approvalId}|${request.commandHash}|${Date.now()}|${Math.random()}`);
    task.addLog('ok', `UserAuth 生物校验通过 · 已签发一次性审批凭证 ${token.substring(0, 12)}…`);
    task.addLog('info', '电脑端校验签名后继续执行，凭证 3 分钟内单次有效');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('approval', '高危操作已批准', `${task.title} · ${request.title}`, 'L3_HIGH');
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
    const runToken = this.runToken;
    const index = task.steps.indexOf(step);
    const t = setTimeout(() => {
      if (runToken !== this.runToken) return;
      this.finishStep(task, index);
    }, 750);
    this.timers.push(t);
    return true;
  }

  rejectApproval(approvalId: string, reason: string): boolean {
    const task = this.host.hostTask();
    if (task === null || task.approval === null || task.approval.approvalId !== approvalId) return false;
    const request = task.approval;
    if (request.status !== 'pending') return false;
    let step: TaskStep | null = null;
    for (let i = 0; i < task.steps.length; i++) {
      if (task.steps[i].stepId === request.stepId) step = task.steps[i];
    }
    if (step === null) return false;
    this.clearApprovalTimer();
    request.status = reason === 'expired' ? 'expired' : 'rejected';
    const index = task.steps.indexOf(step);
    step.status = 'skipped';
    step.metric = '已跳过';
    task.status = 'running';
    task.addLog('muted', reason === 'expired' ? '审批超时未确认 · 已按 Fail-Safe 跳过高危步骤' : '用户跳过了高危步骤');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('approval', reason === 'expired' ? '审批超时自动拒绝' : '用户拒绝高危操作',
      `${task.title} · ${request.title}`, 'L3_HIGH');
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
    const runToken = this.runToken;
    const t = setTimeout(() => {
      if (runToken !== this.runToken) return;
      if (index + 1 >= task.steps.length) {
        task.progress = 100;
        this.completeTask(task);
      } else {
        this.runStep(task, index + 1);
      }
    }, 320);
    this.timers.push(t);
    return true;
  }

  skipApproval(approvalId: string): boolean {
    return this.rejectApproval(approvalId, 'skipped');
  }

  /** 回前台时按墙钟校正：后台可能暂停定时器，不能只依赖本地倒计时。 */
  expireApprovalIfNeeded(): boolean {
    const task = this.host.hostTask();
    if (task === null || task.approval === null || task.approval.status !== 'pending') return false;
    if (!task.approval.isExpired()) return false;
    return this.rejectApproval(task.approval.approvalId, 'expired');
  }

  // ---------------------------------------------------------------- snapshot

  requestSnapshot(): TaskArtifact | null {
    const task = this.host.hostTask();
    if (task === null || (task.status !== 'running' && task.status !== 'awaiting_risk_approval')) return null;
    const fileName = `desktop_snap_${Formatters.two(new Date().getHours())}${Formatters.two(new Date().getMinutes())}.png`;
    const artifact = TaskArtifact.screenshot(fileName,
      '单帧桌面快照由电脑端加密回传\n活动窗口：Finder — ~/Downloads\n分辨率：2560×1440 · WebP E2EE');
    this.host.hostPrepareArtifact(artifact);
    const next = task.artifacts.slice();
    next.push(artifact);
    task.artifacts = next;
    task.addLog('ok', '已向电脑端请求单帧快照，加密回传完成');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('artifact', '请求桌面快照', fileName, 'L1_LOW');
    this.host.hostPublishWidget();
    return artifact;
  }

  // ---------------------------------------------------------------- completion / kill

  private completeTask(task: RemoteTask): void {
    if (this.host.hostTask() !== task) return;
    this.runToken += 1;
    this.stopElapsed();
    this.clearApprovalTimer();
    task.status = 'completed';
    task.progress = 100;
    task.approval = null;
    task.reportSummary = this.buildReport(task);
    const artifacts = this.buildArtifacts(task);
    task.artifacts = artifacts;
    task.addLog('ok', `任务完成 · ${artifacts.length} 个产物已加密回传`);
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('execute', '远程任务完成', task.title, 'L1_LOW');
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
  }

  abortTask(): boolean {
    const task = this.host.hostTask();
    if (task === null || !task.isLive()) return false;
    this.runToken += 1;
    this.stopElapsed();
    this.clearApprovalTimer();
    this.clearPendingTimers();
    if (task.approval !== null && task.approval.status === 'pending') {
      task.approval.status = 'rejected';
    }
    for (let i = 0; i < task.steps.length; i++) {
      const step = task.steps[i];
      if (step.status === 'running' || step.status === 'awaiting_approval') {
        step.status = 'cancelled';
        step.metric = '已中止';
      }
    }
    task.status = 'stopped';
    task.addLog('danger', 'KILL-SWITCH · SIGTERM 已送达子进程组，任务立即终止');
    task.addLog('muted', '已执行的步骤与审计日志已保留，可导出追溯');
    this.host.hostSetTask(task);
    this.host.hostPersistTask(task);
    this.host.hostAddAudit('kill', '触发全局急停', task.title, 'L3_HIGH');
    this.host.hostSyncLiveView(task);
    this.host.hostPublishWidget();
    return true;
  }

  clearCurrent(): void {
    this.runToken += 1;
    this.stopElapsed();
    this.clearApprovalTimer();
    this.clearPendingTimers();
    this.host.hostSetTask(null);
    this.host.hostPublishWidget();
  }

  reset(): void {
    this.runToken += 1;
    this.stopElapsed();
    this.clearApprovalTimer();
    this.clearPendingTimers();
  }

  // ---------------------------------------------------------------- helpers

  private startElapsed(): void {
    this.stopElapsed();
    this.elapsedTimer = setInterval(() => {
      const task = this.host.hostTask();
      if (task === null || !task.isLive()) {
        this.stopElapsed();
        return;
      }
      if (task.status === 'running' || task.status === 'awaiting_risk_approval') {
        task.elapsedSec += 1;
      }
    }, 1000);
  }

  private stopElapsed(): void {
    if (this.elapsedTimer >= 0) {
      clearInterval(this.elapsedTimer);
      this.elapsedTimer = -1;
    }
  }

  private clearApprovalTimer(): void {
    if (this.approvalTimer >= 0) {
      clearInterval(this.approvalTimer);
      this.approvalTimer = -1;
    }
  }

  private clearPendingTimers(): void {
    for (let i = 0; i < this.timers.length; i++) {
      clearTimeout(this.timers[i]);
    }
    this.timers = [];
  }

  private buildReport(task: RemoteTask): string {
    let text = `# ${task.title}\n\n`;
    text += `- 电脑：${task.deviceName}\n`;
    text += `- 完成时间：${Formatters.dateTime(Date.now())}\n`;
    text += `- 端到端加密：${AppConstants.E2EE_CIPHER}（密钥仅存 HUKS）\n`;
    text += `- 高风险审批：${this.approvalLabel(task)}\n\n`;
    text += '## 步骤\n';
    for (let i = 0; i < task.steps.length; i++) {
      const s = task.steps[i];
      const mark = s.status === 'done' ? '✓' : (s.status === 'skipped' ? '↷' : '×');
      const metric = s.metric ? ` · ${s.metric}` : '';
      text += `${i + 1}. ${mark} ${s.title}${metric}\n`;
    }
    text += '\n## 结果\n';
    if (task.templateId === 'clean') {
      text += '- 归档 64 个文件到 Docs / Media / Archives\n';
      text += this.approvalWasUsed(task) ? '- 移入回收站 12 个旧安装包，释放 1.84 GB\n' : '- 高危删除步骤已跳过，未删除任何文件\n';
    } else if (task.templateId === 'mail') {
      text += '- 汇总 14 封未读邮件，提取 6 条紧急待办\n';
    } else if (task.templateId === 'build') {
      text += '- pnpm build 通过：128 modules transformed in 2.4s\n- pnpm test：42 项单测全部通过\n';
    } else {
      text += `- ${task.steps[task.steps.length - 1].logText}\n`;
    }
    text += `\n---\n审批凭证：${this.approvalWasUsed(task) ? '一次性 · 已批准' : '无（高危步骤已跳过）'}\n审计记录：本地 SHA-256 哈希链 · ${task.taskId}\n`;
    return text;
  }

  private approvalLabel(task: RemoteTask): string {
    const approval = task.approval;
    if (approval !== null) {
      if (approval.status === 'approved') return '已批准';
      if (approval.status === 'expired') return '已超时 · 自动跳过';
      if (approval.status === 'rejected') return '已跳过';
      return '待处理';
    }
    // 任务完成后审批对象会被清理，用 L3 步骤的最终状态回填结论
    for (let i = 0; i < task.steps.length; i++) {
      const step = task.steps[i];
      if (step.riskLevel !== 'L3_HIGH') continue;
      if (step.status === 'done') return '已批准';
      if (step.status === 'skipped') return '已跳过';
    }
    return '未触发';
  }

  private approvalWasUsed(task: RemoteTask): boolean {
    for (let i = 0; i < task.steps.length; i++) {
      const s = task.steps[i];
      if (s.riskLevel === 'L3_HIGH' && s.status === 'done') return true;
    }
    return false;
  }

  private buildArtifacts(task: RemoteTask): TaskArtifact[] {
    const template = findWorkflow(task.templateId);
    const out: TaskArtifact[] = [];
    if (template !== null && template.screenshot && template.artifactFileName.endsWith('.png')) {
      const shot = TaskArtifact.screenshot(template.artifactFileName,
        `任务：${task.title}\n电脑：${task.deviceName}\n单帧快照经 E2EE 加密回传，未做像素级串流。`);
      this.host.hostPrepareArtifact(shot);
      out.push(shot);
      const report = TaskArtifact.text('task_summary.md', 'text/markdown', this.buildReport(task));
      this.host.hostPrepareArtifact(report);
      out.push(report);
      return out;
    }
    const name = template !== null ? template.artifactFileName : 'task_report.md';
    const mime = template !== null ? template.artifactMime : 'text/markdown';
    const report = TaskArtifact.text(name, mime, this.buildReport(task));
    this.host.hostPrepareArtifact(report);
    out.push(report);
    if (template !== null && template.screenshot) {
      const shot = TaskArtifact.screenshot(`desktop_snap_${Formatters.two(new Date().getHours())}${Formatters.two(new Date().getMinutes())}.png`,
        '构建终端单帧快照 · 2560×1440 · E2EE 回传');
      this.host.hostPrepareArtifact(shot);
      out.push(shot);
    }
    return out;
  }
}
