import { Layout } from '../common/Layout';
import { Formatters } from '../common/Formatters';
import { RemoteTask, TaskDetailParams } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { Chevron, EmptyHint, SegmentedControl, StatusDot } from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

/** P07 任务记录：按状态筛选历史任务，点开回到完整执行现场。 */
@Entry
@ComponentV2
struct TaskHistoryPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local filter: number = 0;

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private filtered(): RemoteTask[] {
    const out: RemoteTask[] = [];
    for (let i = 0; i < this.store.history.length; i++) {
      const task = this.store.history[i];
      if (this.filter === 0) {
        out.push(task);
      } else if (this.filter === 1 && task.status === 'completed') {
        out.push(task);
      } else if (this.filter === 2 && (task.status === 'stopped' || task.status === 'failed')) {
        out.push(task);
      }
    }
    return out;
  }

  private completedCount(): number {
    let count = 0;
    for (let i = 0; i < this.store.history.length; i++) {
      if (this.store.history[i].status === 'completed') count++;
    }
    return count;
  }

  private interruptedCount(): number {
    let count = 0;
    for (let i = 0; i < this.store.history.length; i++) {
      const status = this.store.history[i].status;
      if (status === 'stopped' || status === 'failed') count++;
    }
    return count;
  }

  private statusTone(task: RemoteTask): string {
    if (task.status === 'completed') return 'online';
    if (task.status === 'stopped' || task.status === 'failed') return 'danger';
    return 'warning';
  }

  @Builder
  statCell(value: string, label: string) {
    Column({ space: 3 }) {
      Text(value)
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      Text(label)
        .fontSize(11)
        .fontColor($r('app.color.text_secondary'))
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  taskRow(task: RemoteTask) {
    Row({ space: 12 }) {
      Column() {
        StatusDot({ tone: this.statusTone(task), pulsing: false })
      }
      .width(28)
      .height(28)
      .borderRadius(9)
      .backgroundColor($r('app.color.bg_elevated'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(task.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (task.isDemo) {
            Text('演示')
              .fontSize(9)
              .fontColor($r('app.color.text_muted'))
              .backgroundColor($r('app.color.fill_subtle'))
              .borderRadius(5)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          }
        }
        Text(`${task.statusLabel()} · ${task.deviceName} · ${Formatters.dateTime(task.updatedAt)}`)
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (task.artifacts.length > 0) {
          Text(`${task.artifacts.length} 个产物 · ${task.artifacts[0].fileName}`)
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Chevron()
    }
    .width('100%')
    .padding(14)
    .borderRadius(14)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .onClick(() => {
      const params: TaskDetailParams = { taskId: task.taskId, focusApproval: false };
      this.getUIContext().getRouter().pushUrl({ url: 'pages/TaskDetailPage', params: params });
    })
  }

  build() {
    Column() {
      DetailHeader({
        title: '任务记录',
        subtitle: `${this.store.history.length} 条 · 本地加密存储`,
        onBack: () => this.getUIContext().getRouter().back()
      })

      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 8 }) {
            this.statCell(`${this.completedCount()}`, '已完成')
            this.statCell(`${this.interruptedCount()}`, '中断 / 急停')
            this.statCell(this.store.verifyAuditChain() ? '连续' : '异常', '审计链')
          }
          .width('100%')
          .padding(16)
          .borderRadius(16)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })

          SegmentedControl({
            options: ['全部', '已完成', '中断 / 急停'],
            selected: this.filter,
            onSelect: (index: number) => {
              this.filter = index;
            }
          })

          if (this.filtered().length === 0) {
            Column() {
              EmptyHint({ title: '暂无任务记录', desc: '去「派活」下发第一条远程任务' })
            }
            .width('100%')
            .padding(20)
          } else {
            ForEach(this.filtered(), (task: RemoteTask) => {
              this.taskRow(task)
            }, (task: RemoteTask) => task.taskId)
          }

          Row().height(24)
        }
        .width('100%')
        .constraintSize({ maxWidth: Layout.listMax(this.store.currentBreakpoint) })
        .padding({ left: Layout.gutter(this.store.currentBreakpoint), right: Layout.gutter(this.store.currentBreakpoint), top: 6 })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: Layout.listMax(this.store.currentBreakpoint) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.bg_canvas'))
  }
}
