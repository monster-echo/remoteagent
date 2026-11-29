import { BreakpointType } from '../common/Constants';
import { DshAutomation, DshSession, DshWorkspace } from '../common/DshTypes';
import { Formatters } from '../common/Formatters';
import { Layout } from '../common/Layout';
import { AppStore } from '../services/AppStore';
import { Chevron, EmptyHint, SectionHeader, SegmentedControl, StatusDot } from '../components/CommonUi';
import { TabHeader } from '../components/NavHeader';

/** Tab 2「工作区」：DSH Workspaces / Sessions / Automation tasks. */
@ComponentV2
export struct CapabilitiesView {
  @Param breakpoint: BreakpointType = 'sm';
  @Param onOpenTask: (taskId: string) => void = (_taskId: string) => {};
  @Param onOpenPairing: () => void = () => {};
  @Param onReconnect: () => void = () => {};
  @Param onOpenE2ee: () => void = () => {};
  @Param onRunAutomation: (automationId: string) => void = (_id: string) => {};
  @Param onToggleAutomation: (automationId: string, active: boolean) => void = (_id: string, _active: boolean) => {};
  @Param onRequirePro: () => void = () => {};
  @Local store: AppStore = AppStore.getInstance();
  @Local segment: number = 0;

  private sessionsOfWorkspace(): DshSession[] {
    const out: DshSession[] = [];
    for (let i = 0; i < this.store.sessions.length && out.length < 12; i++) {
      const item = this.store.sessions[i];
      if (this.store.currentWorkspaceId.length === 0 || item.workspaceId === this.store.currentWorkspaceId) {
        out.push(item);
      }
    }
    return out;
  }

  private workspaceSessions(workspaceId: string): number {
    let count = 0;
    for (let i = 0; i < this.store.sessions.length; i++) {
      if (this.store.sessions[i].workspaceId === workspaceId) count += 1;
    }
    return count;
  }

  @Builder
  workspaceRow(workspace: DshWorkspace) {
    Row({ space: 11 }) {
      Column() {
        Image($r('app.media.ic_folder'))
          .width(16)
          .height(16)
          .fillColor(this.store.currentWorkspaceId === workspace.workspaceId ?
            $r('app.color.action_primary_fg') : $r('app.color.text_secondary'))
      }
      .width(34)
      .height(34)
      .borderRadius(10)
      .backgroundColor(this.store.currentWorkspaceId === workspace.workspaceId ?
        $r('app.color.action_primary_bg') : $r('app.color.bg_elevated'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text(workspace.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(workspace.path)
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(`${this.workspaceSessions(workspace.workspaceId)} 会话`)
        .fontSize(10)
        .fontColor($r('app.color.text_muted'))
      if (this.store.currentWorkspaceId === workspace.workspaceId) {
        Image($r('app.media.ic_check'))
          .width(14)
          .height(14)
          .fillColor($r('app.color.text_primary'))
      } else {
        Chevron()
      }
    }
    .width('100%')
    .height(58)
    .padding({ left: 12, right: 12 })
    .onClick(() => this.store.selectWorkspace(workspace.workspaceId))
  }

  @Builder
  sessionRow(session: DshSession) {
    Row({ space: 10 }) {
      StatusDot({
        tone: session.status === 'completed' ? 'online' :
          (session.status === 'failed' ? 'danger' : (session.status === 'running' ? 'primary' : 'warning')),
        pulsing: session.status === 'running' || session.status === 'awaiting_approval'
      })
      Column({ space: 2 }) {
        Text(session.title)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${session.statusLabel()} · ${session.stepCount} 个工具步骤 · ${Formatters.relative(session.updatedAt)}`)
          .fontSize(10)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Chevron()
    }
    .width('100%')
    .height(56)
    .padding({ left: 12, right: 12 })
    .onClick(() => this.onOpenTask(session.sessionId))
  }

  @Builder
  automationRow(item: DshAutomation) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        StatusDot({ tone: item.active ? 'online' : 'muted' })
        Text(item.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(item.active ? '运行中' : '已暂停')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')

      Text(item.prompt)
        .fontSize(11)
        .lineHeight(17)
        .fontColor($r('app.color.text_secondary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: 8 }) {
        Text(item.schedule.length > 0 ? item.schedule : (item.nextAt > 0 ? Formatters.relative(item.nextAt) : '自定义'))
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
          .layoutWeight(1)
        Button('立即运行')
          .height(28)
          .fontSize(11)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(14)
          .padding({ left: 10, right: 10 })
          .onClick(() => this.onRunAutomation(item.automationId))
        Button(item.active ? '暂停' : '恢复')
          .height(28)
          .fontSize(11)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(14)
          .padding({ left: 10, right: 10 })
          .onClick(() => this.onToggleAutomation(item.automationId, !item.active))
      }
      .width('100%')
    }
    .width('100%')
    .padding(13)
    .borderRadius(14)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  @Builder
  workspacesTab() {
    if (this.store.bridgeState !== 'online') {
      Column({ space: 10 }) {
        Text(this.store.devices.length === 0 ? '还没有连接电脑' : '电脑未连接')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.store.devices.length === 0 ?
          '连接后，这里会显示 DeepSeek Harness 中真实打开的项目与历史会话。' :
          '重新连接中继后，即可浏览电脑上的工作区与会话。')
          .fontSize(12)
          .lineHeight(19)
          .fontColor($r('app.color.text_secondary'))
        Button(this.store.devices.length === 0 ? '连接电脑' : '重新连接')
          .height(36)
          .fontSize(13)
          .fontColor($r('app.color.action_primary_fg'))
          .backgroundColor($r('app.color.action_primary_bg'))
          .borderRadius(18)
          .padding({ left: 16, right: 16 })
          .onClick(() => {
            if (this.store.devices.length === 0) this.onOpenPairing();
            else this.onReconnect();
          })
      }
      .width('100%')
      .padding(20)
      .borderRadius(18)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .alignItems(HorizontalAlign.Start)
    } else {
      Column({ space: 8 }) {
        SectionHeader({ title: '电脑上的项目', trailing: `${this.store.workspaces.length} 个`, inset: 4 })
        if (this.store.workspaces.length === 0) {
          EmptyHint({ title: '电脑端还没有 DSH 项目', desc: '请在 DeepSeek Harness 中打开一个目录后再连接。' })
        } else {
          Column() {
            ForEach(this.store.workspaces, (workspace: DshWorkspace) => {
              this.workspaceRow(workspace)
            }, (workspace: DshWorkspace) => workspace.workspaceId)
          }
          .width('100%')
          .padding({ left: 2, right: 2 })
          .borderRadius(14)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
        }
      }
      .width('100%')

      Column({ space: 8 }) {
        SectionHeader({
          title: '会话',
          trailing: `${this.sessionsOfWorkspace().length}`,
          inset: 4
        })
        if (this.sessionsOfWorkspace().length === 0) {
          EmptyHint({ title: '还没有会话', desc: '回到工作台派活，即可在这个工作区创建真实 DSH 会话。' })
        } else {
          Column() {
            ForEach(this.sessionsOfWorkspace(), (session: DshSession) => {
              this.sessionRow(session)
            }, (session: DshSession) => session.sessionId)
          }
          .width('100%')
          .padding({ left: 2, right: 2 })
          .borderRadius(14)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
        }
      }
      .width('100%')
    }
  }

  @Builder
  automationsTab() {
    Column({ space: 8 }) {
      SectionHeader({
        title: '自动化任务',
        trailing: `${this.store.automations.length}`,
        inset: 4
      })
      if (this.store.automations.length === 0) {
        Column({ space: 8 }) {
          Text('还没有自动化任务')
            .fontSize(13)
            .fontColor($r('app.color.text_primary'))
          Text('可在电脑端 DeepSeek Harness 的「Automation tasks」中创建定时任务，或让 DSH 帮你创建；这里会同步显示并支持运行、暂停。')
            .fontSize(12)
            .lineHeight(19)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .padding(18)
        .borderRadius(16)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .alignItems(HorizontalAlign.Start)
      } else {
        ForEach(this.store.automations, (item: DshAutomation) => {
          this.automationRow(item)
        }, (item: DshAutomation) => item.automationId)
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      TabHeader({
        title: '工作区',
        encrypting: this.store.bridgeState === 'online',
        onLock: () => this.onOpenE2ee()
      }) {
      }

      Scroll() {
        Column({ space: 14 }) {
          SegmentedControl({
            options: ['工作区', '自动化'],
            selected: this.segment,
            onSelect: (index: number) => { this.segment = index; }
          })
          if (this.segment === 0) {
            this.workspacesTab()
          } else {
            this.automationsTab()
          }
          Row().height(20)
        }
        .width('100%')
        .padding({ left: Layout.gutter(this.breakpoint), right: Layout.gutter(this.breakpoint), top: 4 })
        .constraintSize({ maxWidth: Layout.contentMax(this.breakpoint) })
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.bg_canvas'))
  }
}
