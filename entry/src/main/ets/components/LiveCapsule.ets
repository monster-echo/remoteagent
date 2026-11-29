import { Formatters } from '../common/Formatters';
import { RemoteTask } from '../common/Types';
import { StatusDot } from './CommonUi';

/** App 内实况胶囊：对应系统实况窗的本地镜像，保证无实况窗权益时也有全程可见的进度。 */
@ComponentV2
export struct LiveCapsule {
  @Param task: RemoteTask | null = null;
  @Param visible: boolean = true;
  @Param onTap: () => void = () => {};

  private tone(): string {
    if (this.task === null) return 'online';
    if (this.task.status === 'awaiting_risk_approval') return 'warning';
    if (this.task.status === 'stopped' || this.task.status === 'failed') return 'danger';
    return 'online';
  }

  private label(): string {
    if (this.task === null) return '';
    if (this.task.status === 'awaiting_plan_confirm') return '待确认计划';
    if (this.task.status === 'awaiting_risk_approval') return '待审批';
    if (this.task.status === 'completed') return '已完成';
    if (this.task.status === 'stopped') return '已中断';
    if (this.task.status === 'failed') return '已中断';
    return `${this.task.progress}%`;
  }

  build() {
    if (this.visible && this.task !== null) {
      Row({ space: 6 }) {
        StatusDot({ tone: this.tone(), pulsing: this.task.status === 'running' || this.task.status === 'awaiting_risk_approval' })
        Text(this.label())
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        if (this.task.status === 'running' || this.task.status === 'awaiting_risk_approval') {
          Text(this.task.title)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 150 })
        }
      }
      .height(26)
      .padding({ left: 11, right: 12 })
      .borderRadius(13)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .onClick(() => this.onTap())
    }
  }
}
