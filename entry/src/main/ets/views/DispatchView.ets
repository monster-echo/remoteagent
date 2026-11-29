import { BreakpointType } from '../common/Constants';
import { DshSession } from '../common/DshTypes';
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
 * Tab 1「工作台」：选 DSH 工作区 → 输入任务 → 电脑端真实执行。
 * 手机：任务流 + 最近会话 + 底部输入；平板：右侧实时日志。
 */
@ComponentV2
export struct DispatchView {
  @Param breakpoint: BreakpointType = 'sm';
  @Param onDispatchPrompt: (prompt: string) => void = (_prompt: string) => {};
  @Param onOpenDevices: () => void = () => {};
  @Param onOpenE2ee: () => void = () => {};
  @Param onOpenPairing: () => void = () => {};
  @Param onOpenTask: (taskId: string) => void = (_taskId: string) => {};
  @Param onOpenApproval: () => void = () => {};
  @Param onKill: () => void = () => {};
  @Param onClear: () => void = () => {};
  @Param onArtifact: (artifact: TaskArtifact) => void = (_artifact: TaskArtifact) => {};
  @Param onOpenHistory: () => void = () => {};
  @Param onReconnect: () => void = () => {};
  @Param onSelectWorkspace: (workspaceId: string) => void = (_workspaceId: string) => {};
  @Local store: AppStore = AppStore.getInstance();

  private wide(): boolean {
    return Layout.isWide(this.breakpoint);
  }

  private deviceName(): string {
    const dev = this.store.currentDevice();
    return dev !== null ? dev.deviceName : '未配对';
  }

  private deviceMeta(): string {
    if (this.store.devices.length === 0) return '';
    if (this.store.bridgeState === 'online') {
      return this.store.bridgeLatency > 0 ? `中继 · ${this.store.bridgeLatency}ms` : '中继在线';
    }
    if (this.store.bridgeState === 'connecting') return '连接中…';
    if (this.store.bridgeState === 'offline') return '重连中…';
    if (this.store.bridgeState === 'error') return '需重新配对';
    return '未连接';
  }

  private deviceTone(): string {
    if (this.store.bridgeState === 'online') return 'online';
    if (this.store.bridgeState === 'connecting' || this.store.bridgeState === 'offline') return 'warning';
    return 'muted';
  }

  private workspaceMenu(): MenuElement[] {
    const items: MenuElement[] = [];
    for (let i = 0; i < this.store.workspaces.length; i++) {
      const workspace = this.store.workspaces[i];
      items.push({
        value: workspace.title,
        action: () => this.onSelectWorkspace(workspace.workspaceId)
      });
    }
    if (items.length === 0) {
      items.push({ value: '暂无工作区', action: () => {} });
    }
    return items;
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
        .constraintSize({ maxWidth: this.breakpoint === 'sm' ? 82 : 120 })
      Text(this.deviceMeta())
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: this.breakpoint === 'sm' ? 72 : 110 })
    }
    .height(32)
    .padding({ left: 11, right: 11 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .onClick(() => this.onOpenDevices())
  }

  @Builder
  workspaceBar() {
    Row({ space: 10 }) {
      Image($r('app.media.ic_folder'))
        .width(15)
        .height(15)
        .fillColor($r('app.color.text_secondary'))
      Column({ space: 1 }) {
        Text(this.store.currentWorkspace() !== null ? this.store.currentWorkspace()!.title : '选择工作区')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.store.currentWorkspace() !== null ? this.store.currentWorkspace()!.path : '在电脑端 DSH 中打开一个项目')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Chevron()
    }
    .width('100%')
    .height(52)
    .padding({ left: 14, right: 12 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .bindMenu(this.workspaceMenu())
  }

  @Builder
  quickRow(prompt: string, title: string, meta: string, icon: Resource) {
    Row({ space: 12 }) {
      Image(icon)
        .width(17)
        .height(17)
        .fillColor($r('app.color.text_secondary'))
      Column({ space: 2 }) {
        Text(title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(meta)
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Chevron()
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 12 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .onClick(() => this.onDispatchPrompt(prompt))
  }

  @Builder
  quickArea() {
    Column({ space: 8 }) {
      Text('常用指令')
        .fontSize(12)
        .fontColor($r('app.color.text_muted'))
        .width('100%')
        .padding({ left: 4, bottom: 2 })
      this.quickRow('检查当前项目，运行测试，并把失败原因告诉我。', '检查项目并跑测试', '只读 + 终端', $r('app.media.ic_terminal'))
      this.quickRow('总结最近的代码改动，列出风险和下一步建议。', '总结最近改动', '只读', $r('app.media.ic_file'))
      this.quickRow('修复当前构建错误，修改后重新构建验证。', '修复构建错误', '会修改文件', $r('app.media.ic_grid'))
    }
    .width('100%')
  }

  @Builder
  offlineCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        StatusDot({ tone: this.store.devices.length === 0 ? 'muted' : 'warning' })
        Text(this.store.devices.length === 0 ? '还没有连接电脑' : '电脑当前离线')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      Text(this.store.devices.length === 0 ?
        '在电脑端安装 DeepSeek Harness 与随手派插件，扫描控制台二维码即可开始。' :
        (this.store.bridgeMessage.length > 0 ? this.store.bridgeMessage : '正在重新连接中继，请确认电脑端 DSH 正在运行。'))
        .fontSize(12)
        .lineHeight(19)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
      Row({ space: 10 }) {
        Button(this.store.devices.length === 0 ? '连接电脑' : '重新连接')
          .height(38)
          .fontSize(13)
          .fontColor($r('app.color.action_primary_fg'))
          .backgroundColor($r('app.color.action_primary_bg'))
          .borderRadius(19)
          .padding({ left: 18, right: 18 })
          .onClick(() => {
            if (this.store.devices.length === 0) this.onOpenPairing();
            else this.onReconnect();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(20)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  recentRow(session: DshSession) {
    Row({ space: 10 }) {
      StatusDot({ tone: session.status === 'completed' ? 'online' : (session.status === 'failed' ? 'danger' : 'warning') })
      Column({ space: 2 }) {
        Text(session.title)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${session.statusLabel()} · ${Formatters.relative(session.updatedAt)} · ${session.stepCount} 步`)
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
    .onClick(() => this.onOpenTask(session.sessionId))
  }

  private recentSessions(): DshSession[] {
    const out: DshSession[] = [];
    for (let i = 0; i < this.store.sessions.length && out.length < 4; i++) {
      const session = this.store.sessions[i];
      if (this.store.currentWorkspaceId.length > 0 && session.workspaceId !== this.store.currentWorkspaceId) continue;
      if (this.store.task !== null && session.sessionId === this.store.task.taskId) continue;
      out.push(session);
    }
    return out;
  }

  @Builder
  recentArea() {
    if (this.recentSessions().length > 0) {
      SectionHeader({
        title: '最近会话',
        trailing: '全部',
        inset: 4,
        onTap: () => this.onOpenHistory()
      })
      Column() {
        ForEach(this.recentSessions(), (session: DshSession) => {
          this.recentRow(session)
        }, (session: DshSession) => session.sessionId)
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
      .borderRadius(14)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
    }
  }

  @Builder
  taskArea() {
    if (this.store.task !== null) {
      TaskStreamCard({
        task: this.store.task!,
        onKill: () => this.onKill(),
        onApproval: () => this.onOpenApproval(),
        onDetail: () => this.onOpenTask(this.store.task!.taskId),
        onClear: () => this.onClear(),
        onArtifact: (artifact: TaskArtifact) => this.onArtifact(artifact)
      })
    } else if (this.store.bridgeState === 'online') {
      this.quickArea()
    } else {
      this.offlineCard()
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
          Text(this.store.bridgeState === 'online' ? '派活后，这里会实时滚动电脑端日志' : '连接电脑后显示实时执行日志')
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
            this.workspaceBar()
            this.taskArea()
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
          placeholder: '交给电脑上的 DSH…',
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
          this.workspaceBar()
          this.taskArea()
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
          placeholder: '交给电脑上的 DSH…',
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
          title: '工作台',
          encrypting: this.store.bridgeState === 'online',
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
