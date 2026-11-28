import { Formatters } from '../common/Formatters';
import { RemoteTask, TaskArtifact, TaskStep } from '../common/Types';
import { Chevron, RiskPill, StatusDot } from './CommonUi';

/**
 * 派活画布上的任务步骤流卡片。
 *
 * 严格只用 6vp 状态点 + 2vp 进度条表达状态，没有彩色大色块；审批步骤右侧
 * 直接给出「审批」入口，急停按钮始终在首行可达。
 */
@ComponentV2
export struct TaskStreamCard {
  @Param task: RemoteTask = new RemoteTask();
  @Param onSnapshot: () => void = () => {};
  @Param onKill: () => void = () => {};
  @Param onApproval: () => void = () => {};
  @Param onDetail: () => void = () => {};
  @Param onClear: () => void = () => {};
  @Param onOpenPlan: () => void = () => {};
  @Param onArtifact: (artifact: TaskArtifact) => void = (_artifact: TaskArtifact) => {};

  private isLive(): boolean {
    return this.task.status === 'running' || this.task.status === 'awaiting_risk_approval';
  }

  private barColor(): Resource {
    if (this.task.status === 'awaiting_risk_approval') return $r('app.color.dot_warning');
    if (this.task.status === 'stopped' || this.task.status === 'failed') return $r('app.color.dot_danger');
    return $r('app.color.text_primary');
  }

  private lastArtifact(): TaskArtifact | null {
    if (this.task.artifacts.length === 0) return null;
    // 优先展示截图，报告作为次级产物在详情页查看
    for (let i = 0; i < this.task.artifacts.length; i++) {
      if (this.task.artifacts[i].isScreenshot) return this.task.artifacts[i];
    }
    return this.task.artifacts[this.task.artifacts.length - 1];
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
  stepRow(step: TaskStep) {
    Row({ space: 10 }) {
      Row() {
        this.stepIndicator(step)
      }
      .width(18)
      .height(18)
      .justifyContent(FlexAlign.Center)

      Text(step.title)
        .fontSize(14)
        .fontColor(step.status === 'pending' ? $r('app.color.text_muted') :
          (step.status === 'skipped' ? $r('app.color.text_secondary') : $r('app.color.text_primary')))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (step.status === 'awaiting_approval') {
        Button() {
          Row({ space: 5 }) {
            StatusDot({ tone: 'warning', pulsing: true })
            Text('审批')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
          }
        }
        .height(24)
        .padding({ left: 9, right: 9 })
        .backgroundColor($r('app.color.bg_elevated'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .borderRadius(12)
        .onClick(() => this.onApproval())
      } else if (step.status === 'done' && step.riskLevel === 'L3_HIGH') {
        Row({ space: 6 }) {
          RiskPill({ level: step.riskLevel, text: '已批准' })
          Text(step.metric)
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
      } else {
        Text(step.metric)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 24 })
  }

  build() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Text(this.task.title)
          .fontSize(16)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .onClick(() => this.onDetail())

        Row({ space: 6 }) {
          Text(Formatters.clock(this.task.elapsedSec))
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))

          if (this.isLive()) {
            Button('快照')
              .height(30)
              .fontSize(11)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.fill_subtle'))
              .borderRadius(13)
              .padding({ left: 10, right: 10 })
              .onClick(() => this.onSnapshot())

            Button() {
              Row({ space: 5 }) {
                StatusDot({ tone: 'danger' })
                Text('急停')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.dot_danger'))
              }
            }
            .height(30)
            .padding({ left: 10, right: 10 })
            .backgroundColor($r('app.color.danger_soft'))
            .borderRadius(13)
            .onClick(() => this.onKill())
          } else if (this.task.status === 'awaiting_plan_confirm') {
            Button('查看计划')
              .height(30)
              .fontSize(11)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.fill_subtle'))
              .borderRadius(13)
              .padding({ left: 12, right: 12 })
              .onClick(() => this.onOpenPlan())
          } else {
            Button(this.task.status === 'completed' ? '完成' : '关闭')
              .height(30)
              .fontSize(11)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.fill_subtle'))
              .borderRadius(13)
              .padding({ left: 12, right: 12 })
              .onClick(() => this.onClear())
          }
        }
      }
      .width('100%')

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('100%')
          .height(2)
          .borderRadius(1)
          .backgroundColor($r('app.color.fill_strong'))
        Row()
          .width(`${Math.max(0, Math.min(100, this.task.progress))}%`)
          .height(2)
          .borderRadius(1)
          .backgroundColor(this.barColor())
      }
      .width('100%')
      .height(2)

      Column({ space: 12 }) {
        ForEach(this.task.steps, (step: TaskStep) => {
          this.stepRow(step)
        }, (step: TaskStep) => step.stepId)
      }
      .width('100%')

      if (this.task.status === 'awaiting_plan_confirm') {
        Row({ space: 8 }) {
          StatusDot({ tone: 'warning' })
          Text('执行计划待确认，电脑端尚未动手')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
          Button('查看计划')
            .height(28)
            .fontSize(12)
            .fontColor($r('app.color.action_primary_fg'))
            .backgroundColor($r('app.color.action_primary_bg'))
            .borderRadius(14)
            .padding({ left: 12, right: 12 })
            .onClick(() => this.onOpenPlan())
        }
        .width('100%')
        .padding(10)
        .borderRadius(12)
        .backgroundColor($r('app.color.warning_soft'))
      }

      if (this.lastArtifact() !== null) {
        Row({ space: 8 }) {
          Image($r('app.media.ic_file'))
            .width(15)
            .height(15)
            .fillColor($r('app.color.text_secondary'))
          Text(this.lastArtifact()!.fileName)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Chevron()
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(12)
        .backgroundColor($r('app.color.bg_elevated'))
        .onClick(() => this.onArtifact(this.lastArtifact()!))
      }

      Row({ space: 6 }) {
        Text(this.task.status === 'completed' ? '查看完整日志与产物' :
          (this.task.status === 'stopped' ? '查看审计与中断记录' : '查看计划、实时日志与产物'))
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        Chevron()
      }
      .width('100%')
      .padding({ top: 2 })
      .onClick(() => this.onDetail())
    }
    .width('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }
}
