import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { Formatters } from '../common/Formatters';
import { PairedDevice, RemoteTask, RiskApprovalRequest, TaskStep } from '../common/Types';
import { BiometricAuth } from '../services/BiometricAuth';
import { GhostButton, PrimaryButton, RiskPill, StatusDot } from './CommonUi';

/** 计划预览：「先看计划再动手」的确认关卡。 */
@ComponentV2
export struct PlanSheet {
  @Param task: RemoteTask | null = null;
  @Param device: PairedDevice | null = null;
  @Param bioRequired: boolean = true;
  @Param onConfirm: (taskId: string) => void = (_taskId: string) => {};
  @Param onCancel: () => void = () => {};

  private sandboxText(): string {
    if (this.device === null || this.device.sandboxDirs.length === 0) return '未授权目录';
    let text = '';
    for (let i = 0; i < this.device.sandboxDirs.length; i++) {
      if (i > 0) text += ' · ';
      text += `${this.device.sandboxDirs[i].path} ${this.device.sandboxDirs[i].permission === 'read_only' ? 'RO' : 'RW'}`;
    }
    return text;
  }

  build() {
    Column({ space: 16 }) {
      Row({ space: 8 }) {
        Text('执行计划')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        StatusDot({ tone: 'warning' })
        Blank()
        if (this.task !== null) {
          Text(`${this.task.steps.length} 步`)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
      }
      .width('100%')

      if (this.task !== null) {
        Row({ space: 7 }) {
          Image($r('app.media.ic_spark'))
            .width(13)
            .height(13)
            .fillColor($r('app.color.text_secondary'))
          Text('计划确认后，电脑端才会执行')
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
            .layoutWeight(1)
        }
        .width('100%')

        Column({ space: 4 }) {
          Text(this.task.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 6 }) {
            StatusDot({ tone: 'online' })
            Text(`${this.task.deviceName} · 沙箱 ${this.sandboxText()}`)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .maxLines(2)
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('app.color.bg_elevated'))
        .alignItems(HorizontalAlign.Start)

        Column({ space: 0 }) {
          ForEach(this.task.steps, (step: TaskStep, index: number) => {
            Column() {
              Row({ space: 10 }) {
                Text(`${index + 1}`)
                  .fontSize(11)
                  .fontColor($r('app.color.text_secondary'))
                  .width(20)
                  .textAlign(TextAlign.Center)
                Column({ space: 2 }) {
                  Text(step.title)
                    .fontSize(14)
                    .fontColor($r('app.color.text_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(step.toolName)
                    .fontSize(10)
                    .fontColor($r('app.color.text_muted'))
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (step.riskLevel !== 'L1_LOW') {
                  RiskPill({ level: step.riskLevel })
                }
                Text(Formatters.durationMs(step.plannedMs))
                  .fontSize(11)
                  .fontColor($r('app.color.text_secondary'))
                  .width(44)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .padding({ top: 10, bottom: 10, left: 10, right: 10 })

              if (index < this.task!.steps.length - 1) {
                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor($r('app.color.divider'))
                  .margin({ left: 40 })
              }
            }
            .width('100%')
          }, (step: TaskStep) => step.stepId)
        }
        .width('100%')
        .borderRadius(14)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })

        Row({ space: 8 }) {
          Image($r('app.media.ic_shield'))
            .width(15)
            .height(15)
            .fillColor($r('app.color.text_secondary'))
          Text(this.bioRequired ? '高危步骤会再次挂起等待生物验证，未授权目录一律拒绝访问' : '高危步骤会再次挂起等待手动确认，未授权目录一律拒绝访问')
            .fontSize(11)
            .lineHeight(17)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
        }
        .width('100%')

        Row({ space: 10 }) {
          GhostButton({ label: '取消', onTap: () => this.onCancel() })
          Row() {
            PrimaryButton({
              label: '批准并开始',
              onTap: () => {
                if (this.task !== null) this.onConfirm(this.task.taskId);
              }
            })
          }
          .layoutWeight(1.4)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

/**
 * 高危操作审批面板。
 *
 * 默认强制 UserAuth 生物认证；设备无生物特征时退回「手动确认」并在日志留痕，
 * 不把用户卡死在无法审批的演示设备上。审批凭证 3 分钟内单次有效。
 */
@ComponentV2
export struct ApprovalSheet {
  @Param task: RemoteTask | null = null;
  @Param approval: RiskApprovalRequest | null = null;
  @Param bioRequired: boolean = true;
  @Param onApprove: (approvalId: string) => void = (_approvalId: string) => {};
  @Param onSkip: (approvalId: string) => void = (_approvalId: string) => {};
  @Param onAbort: () => void = () => {};
  @Param onResolved: () => void = () => {};
  @Local verifying: boolean = false;
  @Local closed: boolean = false;
  private watchTimer: number = -1;

  aboutToAppear(): void {
    this.watchTimer = setInterval(() => {
      if (this.approval === null || this.approval.status !== 'pending') {
        if (!this.closed) {
          this.closed = true;
          this.clearWatch();
          setTimeout(() => this.onResolved(), 500);
        }
      }
    }, 500);
  }

  aboutToDisappear(): void {
    this.clearWatch();
  }

  private clearWatch(): void {
    if (this.watchTimer >= 0) {
      clearInterval(this.watchTimer);
      this.watchTimer = -1;
    }
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (_e) {
      // best-effort
    }
  }

  private async approve(): Promise<void> {
    if (this.approval === null || this.task === null || this.verifying) return;
    if (this.approval.status !== 'pending') {
      this.toast('该审批已结束');
      return;
    }
    if (this.approval.isExpired()) {
      this.toast('审批已超时，已按 Fail-Safe 拒绝');
      return;
    }
    this.verifying = true;
    try {
      if (this.bioRequired) {
        if (BiometricAuth.isSupported()) {
          const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
          const ok = await BiometricAuth.authenticate(context, '确认授权电脑执行高危操作');
          if (!ok) {
            this.verifying = false;
            this.toast('未通过身份验证；如设备无可用生物特征，可在设置关闭强制验证后手动确认');
            return;
          }
        } else {
          this.toast('当前设备不支持生物识别，已记录为手动确认');
          this.task.addLog('warn', '设备不支持生物识别 · 用户手动确认高危操作');
        }
      }
      const approvalId = this.approval.approvalId;
      this.onApprove(approvalId);
    } finally {
      this.verifying = false;
    }
  }

  private toolLabel(): string {
    if (this.approval === null) return '执行操作';
    const name = this.approval.toolName.toLowerCase();
    if (name === 'bash' || name === 'shell' || name === 'exec' || name === 'terminal') return '执行终端命令';
    if (name === 'write' || name === 'edit' || name === 'apply_patch') return '修改工作区文件';
    if (name === 'read') return '读取工作区文件';
    return this.approval.toolName;
  }

  private countdown(): string {
    if (this.approval === null) return '00:00';
    return this.countdownLabel(this.approval.remainingSec);
  }

  private countdownLabel(seconds: number): string {
    const safe = Math.max(0, seconds);
    const minutes = Math.floor(safe / 60);
    const rest = safe % 60;
    return `${minutes}分${rest < 10 ? '0' : ''}${rest}秒`;
  }

  private resultText(): string {
    if (this.approval === null) return '';
    if (this.approval.status === 'approved') return '已批准，电脑端继续执行';
    if (this.approval.status === 'rejected') return '已拒绝，高危步骤已跳过';
    if (this.approval.status === 'expired') return '已超时，按 Fail-Safe 自动拒绝';
    return '';
  }

  @Builder
  targetLine(text: string) {
    Row({ space: 8 }) {
      StatusDot({ tone: 'danger' })
      Text(text)
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: 3, bottom: 3 })
  }

  build() {
    Column({ space: 14 }) {
      if (this.approval !== null && this.task !== null) {
        Row({ space: 8 }) {
          StatusDot({ tone: this.approval.status === 'pending' ? 'warning' : 'online', pulsing: this.approval.status === 'pending' })
          Text('操作审批')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Blank()
          if (this.approval.status === 'pending') {
            Text(`${this.countdown()}后失效`)
              .fontSize(11)
              .fontColor($r('app.color.text_muted'))
          }
        }
        .width('100%')

        Column({ space: 4 }) {
          Text(this.toolLabel())
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(`${this.approval.riskLabel()} · ${this.approval.deviceName} · 路径校验：已通过`)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Column({ space: 6 }) {
          Row() {
            Text('待执行命令')
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
            Blank()
            Text('单次授权')
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
          }
          .width('100%')
          Scroll() {
            Text(this.approval.commandText)
              .fontSize(12)
              .fontFamily('monospace')
              .lineHeight(18)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .textAlign(TextAlign.Start)
          }
          .align(Alignment.Top)
          .width('100%')
          .height(96)
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('app.color.bg_elevated'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Row() {
            Text(this.approval.targets.length === 0 ? '影响范围：未确认' : `影响范围：${this.approval.targets.length} 个目标`)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
            Blank()
            Text('仅对当前命令生效')
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
          }
          .width('100%')
          .margin({ bottom: 4 })

          ForEach(this.approval.targets.slice(0, 6), (target: string) => {
            this.targetLine(target)
          }, (target: string, index: number) => `${index}_${target}`)

          if (this.approval.targets.length > 6) {
            Text(`… 以及另外 ${this.approval.targets.length - 6} 项`)
              .fontSize(11)
              .fontColor($r('app.color.text_muted'))
              .width('100%')
              .padding({ top: 4 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        if (this.approval.status === 'pending') {
          Column({ space: 10 }) {
            PrimaryButton({
              label: this.verifying ? '正在验证…' : (this.bioRequired ? '验证并允许执行' : '允许本次执行'),
              busy: this.verifying,
              onTap: () => {
                this.approve();
              }
            })
            Text(this.bioRequired ? '将通过系统指纹或人脸确认你的身份' : '仅对当前命令生效，不会记住此授权')
              .fontSize(11)
              .fontColor($r('app.color.text_muted'))
              .width('100%')
              .textAlign(TextAlign.Center)
          }
          .width('100%')

          Row({ space: 10 }) {
            GhostButton({
              label: '跳过此步',
              onTap: () => {
                if (this.approval !== null) this.onSkip(this.approval.approvalId);
              }
            })
            GhostButton({
              label: '终止任务',
              danger: true,
              onTap: () => this.onAbort()
            })
          }
          .width('100%')

          Text('关闭面板不会自动拒绝；请选择跳过或终止')
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
            .width('100%')
            .textAlign(TextAlign.Center)
        } else {
          Column({ space: 6 }) {
            Text(this.resultText())
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text('本次审批凭证已失效，不可复用')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .padding(14)
          .borderRadius(12)
          .backgroundColor($r('app.color.bg_elevated'))
          .alignItems(HorizontalAlign.Center)
        }
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}
