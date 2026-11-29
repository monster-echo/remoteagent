import { promptAction } from '@kit.ArkUI';
import { Formatters } from '../common/Formatters';
import { Layout } from '../common/Layout';
import { RemoteTask, TaskArtifact, TaskDetailParams, TaskLogLine, TaskStep } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { ApprovalSheet } from '../components/PlanApprovalSheets';
import { ArtifactSheet } from '../components/ArtifactSheet';
import {
  Chevron,
  EmptyHint,
  RiskPill,
  SegmentedControl,
  StatusDot
} from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

/** P02 任务详情：计划 / 实时日志 / 产物三视图 + 内联高危审批与急停。 */
@Entry
@ComponentV2
struct TaskDetailPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local task: RemoteTask | null = null;
  @Local segment: number = 0;
  @Local focusApproval: boolean = false;
  @Local artifact: TaskArtifact | null = null;
  @Local showArtifact: boolean = false;
  private logScroll: Scroller = new Scroller();

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as TaskDetailParams | undefined;
    const taskId = params !== undefined && params.taskId !== undefined ? params.taskId : '';
    if (taskId.length > 0) {
      this.task = this.store.findTask(taskId);
      this.store.requestHistory(taskId);
    } else {
      this.task = this.store.task;
    }
    if (this.task !== null) {
      this.focusApproval = this.task.status === 'awaiting_risk_approval';
      this.segment = this.task.status === 'completed' ? 2 : 0;
    }
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 1800 });
    } catch (_e) {
      // best-effort
    }
  }

  private abort(): void {
    if (this.task === null) return;
    const ok = this.store.abortTask();
    this.toast(ok ? '已发送急停指令，DSH 正在取消' : '任务已结束');
  }

  private openArtifact(artifact: TaskArtifact): void {
    this.artifact = artifact;
    this.showArtifact = true;
  }

  private stepTone(step: TaskStep): string {
    if (step.status === 'awaiting_approval') return 'warning';
    if (step.status === 'cancelled' || step.status === 'failed') return 'danger';
    if (step.status === 'done') return 'online';
    return 'muted';
  }

  @Builder
  stepIndicator(step: TaskStep) {
    if (step.status === 'done') {
      Image($r('app.media.ic_check'))
        .width(14)
        .height(14)
        .fillColor($r('app.color.text_primary'))
    } else if (step.status === 'running') {
      LoadingProgress()
        .width(15)
        .height(15)
        .color($r('app.color.text_primary'))
    } else if (step.status === 'awaiting_approval') {
      StatusDot({ tone: 'warning', pulsing: true, dotSize: 7 })
    } else if (step.status === 'cancelled' || step.status === 'failed') {
      StatusDot({ tone: 'danger', dotSize: 7 })
    } else if (step.status === 'skipped') {
      Text('—')
        .fontSize(12)
        .fontColor($r('app.color.text_muted'))
    } else {
      Row()
        .width(6)
        .height(6)
        .borderRadius(3)
        .border({ width: 1.2, color: $r('app.color.text_muted') })
    }
  }

  @Builder
  summaryCard() {
    if (this.task !== null) {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          StatusDot({
            tone: this.task!.status === 'awaiting_risk_approval' ? 'warning' :
              (this.task!.status === 'completed' ? 'online' :
                (this.task!.status === 'stopped' || this.task!.status === 'failed' ? 'danger' : 'primary')),
            pulsing: this.task!.isLive()
          })
          Text(this.task!.title)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(2)
            .layoutWeight(1)
          Text(this.task!.statusLabel())
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')

        Row({ space: 10 }) {
          Text(this.task!.deviceName)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
          Text('·')
            .fontSize(11)
            .fontColor($r('app.color.text_muted'))
          Text(Formatters.dateTime(this.task!.createdAt))
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
          Blank()
          Text(Formatters.clock(this.task!.elapsedSec))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')

        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('100%')
            .height(2)
            .borderRadius(1)
            .backgroundColor($r('app.color.fill_strong'))
          Row()
            .width(`${Math.max(0, Math.min(100, this.task!.progress))}%`)
            .height(2)
            .borderRadius(1)
            .backgroundColor(this.task!.status === 'awaiting_risk_approval'
              ? $r('app.color.dot_warning')
              : (this.task!.status === 'stopped' ? $r('app.color.dot_danger') : $r('app.color.text_primary')))
        }
        .width('100%')
        .height(2)

        Row({ space: 8 }) {
          StatusDot({ tone: 'online' })
          Text('AES-256-GCM · E2EE · 密钥仅存 HUKS')
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
          Blank()
          Text(Formatters.percent(this.task!.progress))
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')

        if (this.task!.status === 'running' || this.task!.status === 'awaiting_risk_approval') {
          Row({ space: 10 }) {
            Button('一键急停')
              .width('100%')
              .height(38)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.dot_danger'))
              .backgroundColor($r('app.color.danger_soft'))
              .borderRadius(19)
              .onClick(() => this.abort())
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding(16)
      .borderRadius(18)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  approvalBanner() {
    if (this.task !== null && this.task!.status === 'awaiting_risk_approval' && !this.focusApproval) {
      Row({ space: 8 }) {
        StatusDot({ tone: 'warning', pulsing: true })
        Column({ space: 2 }) {
          Text('高危操作等待你确认')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text('电脑端已挂起，超时 3 分钟自动拒绝')
            .fontSize(10)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Button('去审批')
          .height(30)
          .fontSize(12)
          .fontColor($r('app.color.action_primary_fg'))
          .backgroundColor($r('app.color.action_primary_bg'))
          .borderRadius(15)
          .padding({ left: 14, right: 14 })
          .onClick(() => {
            this.focusApproval = true;
          })
      }
      .width('100%')
      .padding(12)
      .borderRadius(14)
      .backgroundColor($r('app.color.warning_soft'))
    }
  }

  @Builder
  planTab() {
    if (this.task !== null) {
      Column({ space: 10 }) {
        ForEach(this.task!.steps, (step: TaskStep, index: number) => {
          Column({ space: 8 }) {
            Row({ space: 10 }) {
              Row() {
                this.stepIndicator(step)
              }
              .width(18)
              .height(18)
              .justifyContent(FlexAlign.Center)

              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(`${index + 1}. ${step.title}`)
                    .fontSize(14)
                    .fontColor(step.status === 'pending' ? $r('app.color.text_muted') : $r('app.color.text_primary'))
                    .maxLines(2)
                    .layoutWeight(1)
                  if (step.riskLevel !== 'L1_LOW') {
                    RiskPill({ level: step.riskLevel })
                  }
                }
                Text(`${step.toolName} · ${step.status === 'done' ? Formatters.durationMs(step.durationMs) : '预计 ' + Formatters.durationMs(step.plannedMs)}`)
                  .fontSize(10)
                  .fontColor($r('app.color.text_muted'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (step.metric) {
                Text(step.metric)
                  .fontSize(11)
                  .fontColor($r('app.color.text_secondary'))
              }
            }
            .width('100%')

            if (step.riskLevel === 'L3_HIGH' && step.commandText) {
              Text(step.commandText)
                .fontSize(11)
                .fontFamily('monospace')
                .lineHeight(17)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
                .padding(10)
                .borderRadius(10)
                .backgroundColor($r('app.color.bg_elevated'))
            }
          }
          .width('100%')
          .padding(12)
          .borderRadius(14)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
          .alignItems(HorizontalAlign.Start)
        }, (step: TaskStep) => step.stepId)
      }
      .width('100%')
    }
  }

  @Builder
  logTab() {
    if (this.task !== null) {
      Column({ space: 8 }) {
        Row() {
          Text(`${this.task!.logs.length} 行 · 端侧加密传输`)
            .fontSize(11)
            .fontColor($r('app.color.text_muted'))
          Blank()
          Text('只读')
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
        }
        .width('100%')

        Scroll(this.logScroll) {
          Column({ space: 7 }) {
            ForEach(this.task!.logs, (line: TaskLogLine, index: number) => {
              Row({ space: 7 }) {
                Row() {
                  StatusDot({
                    tone: line.level === 'danger' ? 'danger' :
                      (line.level === 'warn' ? 'warning' : (line.level === 'ok' ? 'online' : 'muted'))
                  })
                }
                .width(10)
                .padding({ top: 5 })
                .alignItems(VerticalAlign.Top)
                Text(line.ts)
                  .fontSize(10)
                  .fontFamily('monospace')
                  .fontColor($r('app.color.text_muted'))
                Text(line.text)
                  .fontSize(11)
                  .fontFamily('monospace')
                  .lineHeight(17)
                  .fontColor(line.level === 'muted' ? $r('app.color.text_muted') : $r('app.color.text_secondary'))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }, (line: TaskLogLine, index: number) => `${index}_${line.ts}_${line.text}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(12)
        }
        .width('100%')
        .height(Math.min(420, Math.max(240, this.store.windowHeightVp * 0.42)))
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .borderRadius(14)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
      }
      .width('100%')
    }
  }

  @Builder
  artifactTab() {
    if (this.task !== null) {
      Column({ space: 10 }) {
        if (this.task!.reportSummary.length > 0) {
          Column({ space: 6 }) {
            Text('执行结果')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Text(this.task!.reportSummary)
              .fontSize(13)
              .lineHeight(21)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .maxLines(40)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .padding(14)
          .borderRadius(14)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
          .alignItems(HorizontalAlign.Start)
        }
        if (this.task!.artifacts.length === 0) {
          if (this.task!.reportSummary.length === 0) {
            EmptyHint({ title: '还没有执行结果', desc: '会话完成后，模型回答与产物会显示在这里' })
          }
        } else {
          ForEach(this.task!.artifacts, (artifact: TaskArtifact) => {
            Row({ space: 10 }) {
              Column() {
                Image(artifact.isScreenshot ? $r('app.media.ic_camera') : $r('app.media.ic_file'))
                  .width(18)
                  .height(18)
                  .fillColor($r('app.color.text_secondary'))
              }
              .width(38)
              .height(38)
              .borderRadius(11)
              .backgroundColor($r('app.color.bg_elevated'))
              .justifyContent(FlexAlign.Center)

              Column({ space: 2 }) {
                Text(artifact.fileName)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(`${artifact.isScreenshot ? '加密截图' : '加密文档'} · ${Formatters.bytes(artifact.sizeBytes)}`)
                  .fontSize(10)
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              Chevron()
            }
            .width('100%')
            .padding(12)
            .borderRadius(14)
            .backgroundColor($r('app.color.bg_surface'))
            .border({ width: 0.5, color: $r('app.color.border_subtle') })
            .onClick(() => this.openArtifact(artifact))
          }, (artifact: TaskArtifact) => artifact.artifactId)
        }
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      DetailHeader({
        title: '任务详情',
        subtitle: this.task !== null ? `${this.task!.statusLabel()} · ${this.task!.deviceName}` : '任务不存在',
        rightLabel: this.task !== null &&
          (this.task!.status === 'running' || this.task!.status === 'awaiting_risk_approval') ? '急停' : '',
        onBack: () => this.getUIContext().getRouter().back(),
        onRight: () => this.abort()
      })

      if (this.task === null) {
        Column() {
          EmptyHint({ title: '任务不存在', desc: '可能已被抹除或尚未同步' })
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Column({ space: 14 }) {
            this.summaryCard()
            this.approvalBanner()

            if (this.focusApproval && this.task!.status === 'awaiting_risk_approval' && this.task!.approval !== null) {
              Column() {
                ApprovalSheet({
                  task: this.task,
                  approval: this.task!.approval,
                  bioRequired: this.store.settings.bioAuthRequired,
                  onApprove: (approvalId: string) => {
                    const ok = this.store.approveApproval(approvalId);
                    this.toast(ok ? '已批准，电脑端继续执行' : '审批已失效');
                  },
                  onSkip: (approvalId: string) => {
                    this.store.skipApproval(approvalId);
                    this.toast('已跳过高危步骤');
                  },
                  onAbort: () => this.abort(),
                  onResolved: () => {
                    this.focusApproval = false;
                  }
                })
              }
              .width('100%')
              .borderRadius(18)
              .backgroundColor($r('app.color.bg_surface'))
              .border({ width: 0.5, color: $r('app.color.border_subtle') })
            }

            SegmentedControl({
              options: ['步骤', '日志', '结果'],
              selected: this.segment,
              onSelect: (index: number) => {
                this.segment = index;
              }
            })

            if (this.segment === 0) {
              this.planTab()
              if (this.task!.status === 'completed' && this.task!.reportSummary) {
                Column({ space: 4 }) {
                  Text('执行摘要')
                    .fontSize(12)
                    .fontColor($r('app.color.text_secondary'))
                  Text(this.task!.reportSummary)
                    .fontSize(11)
                    .fontFamily('monospace')
                    .lineHeight(18)
                    .fontColor($r('app.color.text_primary'))
                    .maxLines(12)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .padding(14)
                .borderRadius(14)
                .backgroundColor($r('app.color.bg_surface'))
                .border({ width: 0.5, color: $r('app.color.border_subtle') })
                .alignItems(HorizontalAlign.Start)
              }
            } else if (this.segment === 1) {
              this.logTab()
            } else {
              this.artifactTab()
            }

            Row().height(24)
          }
          .width('100%')
          .constraintSize({ maxWidth: Layout.detailMax(this.store.currentBreakpoint) })
          .padding({ left: Layout.gutter(this.store.currentBreakpoint), right: Layout.gutter(this.store.currentBreakpoint), top: 4 })
        }
      .align(Alignment.Top)
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: Layout.detailMax(this.store.currentBreakpoint) })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.bg_canvas'))
    .bindSheet(this.showArtifact, this.artifactSheet(), {
      height: Math.min(680, Math.max(440, this.store.windowHeightVp * 0.78)),
      dragBar: true,
      backgroundColor: $r('app.color.bg_surface'),
      preferType: this.store.currentBreakpoint === 'sm' ? SheetType.BOTTOM : SheetType.CENTER,
      width: this.store.currentBreakpoint === 'sm' ? undefined : 560,
      onDisappear: () => {
        this.showArtifact = false;
      }
    })
  }

  @Builder
  artifactSheet() {
    ArtifactSheet({
      artifact: this.artifact,
      onClose: () => {
        this.showArtifact = false;
      }
    })
  }
}
