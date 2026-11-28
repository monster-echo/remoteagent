import { BreakpointType } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import { Layout } from '../common/Layout';
import { RemoteTask, TaskArtifact, TaskLogLine } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { Chevron, SectionHeader, StatusDot } from '../components/CommonUi';
import { Composer } from '../components/Composer';
import { LiveCapsule } from '../components/LiveCapsule';
import { TabHeader } from '../components/NavHeader';
import { TaskStreamCard } from '../components/TaskStreamCard';

/**
 * Tab 1「派活」：唯一核心定制画布。
 *
 * 手机：大标题 + 实况胶囊 + 步骤流/快捷派发 + 悬浮输入胶囊。
 * 平板/PC：左栏派活流，右栏实时日志与产物，避免把手机布局横向拉长。
 */
@ComponentV2
export struct DispatchView {
  @Param breakpoint: BreakpointType = 'sm';
  @Param onDispatchTemplate: (templateId: string) => void = (_templateId: string) => {};
  @Param onDispatchPrompt: (prompt: string) => void = (_prompt: string) => {};
  @Param onOpenDevices: () => void = () => {};
  @Param onOpenE2ee: () => void = () => {};
  @Param onOpenPairing: () => void = () => {};
  @Param onOpenPlan: () => void = () => {};
  @Param onOpenTask: (taskId: string) => void = (_taskId: string) => {};
  @Param onOpenApproval: () => void = () => {};
  @Param onKill: () => void = () => {};
  @Param onSnapshot: () => void = () => {};
  @Param onClear: () => void = () => {};
  @Param onArtifact: (artifact: TaskArtifact) => void = (_artifact: TaskArtifact) => {};
  @Param onOpenHistory: () => void = () => {};
  @Param onRestoreDemo: () => void = () => {};
  @Local store: AppStore = AppStore.getInstance();

  private wide(): boolean {
    return Layout.isWide(this.breakpoint);
  }

  private deviceName(): string {
    const dev = this.store.currentDevice();
    return dev !== null ? dev.deviceName : '未配对';
  }

  private deviceMeta(): string {
    const dev = this.store.currentDevice();
    if (dev === null) return '';
    if (!dev.isOnline()) return '离线';
    return `${dev.modeLabel()} · ${Formatters.rtt(dev.rttMs)}`;
  }

  private deviceTone(): string {
    const dev = this.store.currentDevice();
    if (dev === null || !dev.isOnline()) return 'muted';
    return 'online';
  }

  @Builder
  devicePill() {
    Row({ space: 6 }) {
      StatusDot({ tone: this.deviceTone() })
      Text(this.deviceName())
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: this.breakpoint === 'sm' ? 76 : 108 })
      if (this.deviceMeta().length > 0) {
        Text(this.deviceMeta())
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: this.breakpoint === 'sm' ? 66 : 100 })
      }
    }
    .height(32)
    .padding({ left: 11, right: 11 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .onClick(() => this.onOpenDevices())
  }

  @Builder
  quickRow(id: string, title: string, meta: string, icon: Resource) {
    Row({ space: 12 }) {
      Image(icon)
        .width(17)
        .height(17)
        .fillColor($r('app.color.text_secondary'))
      Text(title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Text(meta)
        .fontSize(11)
        .fontColor($r('app.color.text_muted'))
      Chevron()
    }
    .width('100%')
    .height(54)
    .padding({ left: 16, right: 12 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .onClick(() => this.onDispatchTemplate(id))
  }

  @Builder
  emptyState() {
    Column({ space: 8 }) {
      if (this.store.devices.length === 0) {
        Column({ space: 10 }) {
          Text('还没有受控电脑')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text('在电脑端启动 remoteagentd，用随手派扫描配对二维码即可开始派活')
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
          Row({ space: 10 }) {
            Button('扫码配对')
              .height(38)
              .fontSize(13)
              .fontColor($r('app.color.action_primary_fg'))
              .backgroundColor($r('app.color.action_primary_bg'))
              .borderRadius(19)
              .padding({ left: 18, right: 18 })
              .onClick(() => this.onOpenPairing())
            Button('恢复演示数据')
              .height(38)
              .fontSize(13)
              .fontColor($r('app.color.text_primary'))
              .backgroundColor($r('app.color.fill_subtle'))
              .borderRadius(19)
              .padding({ left: 16, right: 16 })
              .onClick(() => this.onRestoreDemo())
          }
        }
        .width('100%')
        .padding(20)
        .borderRadius(18)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .alignItems(HorizontalAlign.Center)
      } else {
        Text('快捷派发')
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
          .width('100%')
          .padding({ left: 4, bottom: 2 })

        this.quickRow('clean', '清理下载目录', '含审批', $r('app.media.ic_folder'))
        this.quickRow('mail', '汇总未读邮件', '只读', $r('app.media.ic_mail'))
        this.quickRow('build', '执行构建巡检', '白名单', $r('app.media.ic_terminal'))
      }
    }
    .width('100%')
  }

  @Builder
  recentRow(task: RemoteTask) {
    Row({ space: 10 }) {
      StatusDot({ tone: task.status === 'completed' ? 'online' : (task.status === 'stopped' ? 'danger' : 'warning') })
      Column({ space: 2 }) {
        Text(task.title)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${task.statusLabel()} · ${Formatters.relative(task.updatedAt)} · ${task.deviceName}`)
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Chevron()
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 10, bottom: 10 })
    .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
    .onClick(() => this.onOpenTask(task.taskId))
  }

  @Builder
  taskArea() {
    if (this.store.task !== null) {
      TaskStreamCard({
        task: this.store.task!,
        onSnapshot: () => this.onSnapshot(),
        onKill: () => this.onKill(),
        onApproval: () => this.onOpenApproval(),
        onDetail: () => this.onOpenTask(this.store.task!.taskId),
        onClear: () => this.onClear(),
        onOpenPlan: () => this.onOpenPlan(),
        onArtifact: (artifact: TaskArtifact) => this.onArtifact(artifact)
      })
    } else {
      this.emptyState()
    }
  }

  @Builder
  recentArea() {
    if (this.store.recentHistory(3).length > 0) {
      SectionHeader({
        title: '最近任务',
        trailing: '全部',
        inset: 4,
        onTap: () => this.onOpenHistory()
      })
      Column() {
        ForEach(this.store.recentHistory(3), (task: RemoteTask) => {
          this.recentRow(task)
        }, (task: RemoteTask) => task.taskId)
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
      .borderRadius(14)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
    }
  }

  @Builder
  demoHint() {
    if (this.store.isDemoMode()) {
      Row({ space: 6 }) {
        StatusDot({ tone: 'muted' })
        Text('演示数据 · 可在设置中吊销')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
          .maxLines(2)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 4, top: 6 })
    }
  }

  @Builder
  logsPanel() {
    Column({ space: 10 }) {
      Row() {
        Text('实时执行日志')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Blank()
        if (this.store.task !== null) {
          Text(this.store.task!.statusLabel())
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }
      }
      .width('100%')

      if (this.store.task !== null) {
        Scroll() {
          Column({ space: 6 }) {
            ForEach(this.store.task!.logs, (line: TaskLogLine, index: number) => {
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
                  .lineHeight(16)
                  .fontColor(line.level === 'muted' ? $r('app.color.text_muted') : $r('app.color.text_secondary'))
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }, (line: TaskLogLine, index: number) => `${index}_${line.ts}_${line.text}`)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      .align(Alignment.Top)
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        if (this.store.task!.artifacts.length > 0) {
          Column({ space: 6 }) {
            Text('产物')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            ForEach(this.store.task!.artifacts, (artifact: TaskArtifact) => {
              Row({ space: 8 }) {
                Image($r('app.media.ic_file'))
                  .width(13)
                  .height(13)
                  .fillColor($r('app.color.text_secondary'))
                Text(artifact.fileName)
                  .fontSize(12)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Chevron()
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(10)
              .backgroundColor($r('app.color.bg_elevated'))
              .onClick(() => this.onArtifact(artifact))
            }, (artifact: TaskArtifact) => artifact.artifactId)
          }
          .width('100%')
        }
      } else {
        Column({ space: 10 }) {
          Image($r('app.media.ic_terminal'))
            .width(22)
            .height(22)
            .fillColor($r('app.color.text_muted'))
          Text('派活后，这里会实时滚动电脑端日志')
            .fontSize(11)
            .fontColor($r('app.color.text_muted'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .padding(16)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  @Builder
  wideBody() {
    Row({ space: 16 }) {
      Column() {
        Scroll() {
          Column({ space: 14 }) {
            this.taskArea()
            this.demoHint()
            this.recentArea()
            Row().height(6)
          }
          .width('100%')
        }
      .align(Alignment.Top)
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Composer({
          placeholder: '描述任务，电脑端执行…',
          onSend: (text: string) => this.onDispatchPrompt(text)
        })
          .width('100%')
          .constraintSize({ maxWidth: Layout.composerMax(this.breakpoint) })
      }
      .layoutWeight(1.15)
      .height('100%')
      .padding({ top: 6, bottom: 10 })

      Column() {
        this.logsPanel()
      }
      .layoutWeight(0.85)
      .height('100%')
      .padding({ top: 6, bottom: 10 })
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  phoneBody() {
    Column() {
      Scroll() {
        Column({ space: 14 }) {
          this.taskArea()
          this.demoHint()
          this.recentArea()
          Row().height(8)
        }
        .width('100%')
        .padding({ left: Layout.gutter(this.breakpoint), right: Layout.gutter(this.breakpoint) })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Column() {
        Composer({
          placeholder: '描述任务，电脑端执行…',
          onSend: (text: string) => this.onDispatchPrompt(text)
        })
      }
      .width('100%')
      .padding({
        left: Layout.gutter(this.breakpoint),
        right: Layout.gutter(this.breakpoint),
        bottom: 8,
        top: 6
      })
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Column() {
      Column() {
        Row() {
          Blank()
          if (this.store.task !== null) {
            LiveCapsule({
              task: this.store.task!,
              visible: true,
              onTap: () => {
                if (this.store.task!.status === 'awaiting_risk_approval') {
                  this.onOpenApproval();
                } else {
                  this.onOpenTask(this.store.task!.taskId);
                }
              }
            })
          }
          Blank()
        }
        .width('100%')
        .height(this.store.task !== null ? 30 : 0)
        .padding({ top: 2 })

        TabHeader({
          title: '派活',
          encrypting: this.store.task !== null && this.store.task!.isLive(),
          onLock: () => this.onOpenE2ee()
        }) {
          this.devicePill()
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: Layout.contentMax(this.breakpoint) })
      .padding({ left: this.wide() ? 6 : 0, right: this.wide() ? 6 : 0 })

      if (this.wide()) {
        Column() {
          this.wideBody()
        }
        .width('100%')
        .layoutWeight(1)
        .constraintSize({ maxWidth: Layout.contentMax(this.breakpoint) })
        .padding({ left: 6, right: 6 })
      } else {
        Column() {
          this.phoneBody()
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }
}
