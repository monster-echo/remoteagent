import { Layout } from '../common/Layout';
import { Formatters } from '../common/Formatters';
import { AuditRecord } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { EmptyHint, StatusDot } from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

/** P06 附属：本地不可篡改审计日志（SHA-256 哈希链，默认保留 30 天）。 */
@Entry
@ComponentV2
struct AuditLogPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local chainOk: boolean = true;
  @Local chainChecked: boolean = false;

  aboutToAppear(): void {
    this.checkChain();
  }

  private async checkChain(): Promise<void> {
    this.chainChecked = false;
    const ok = await this.store.verifyAuditChainAsync();
    this.chainOk = ok;
    this.chainChecked = true;
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private confirmClear(): void {
    this.getUIContext().showAlertDialog({
      title: '清空审计日志？',
      message: '将删除本机全部审计记录，哈希链会重新从 Genesis 开始。电脑端执行记录不受影响。',
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '清空',
        fontColor: $r('app.color.dot_danger'),
        action: () => {
          this.store.clearAudits().then(() => this.checkChain()).catch(() => {});
        }
      }
    });
  }

  private riskTone(record: AuditRecord): string {
    if (record.risk === 'L3_HIGH') return 'danger';
    if (record.risk === 'L2_MEDIUM') return 'warning';
    return 'muted';
  }

  @Builder
  logRow(record: AuditRecord, last: boolean) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        StatusDot({ tone: this.riskTone(record) })
        Text(record.categoryLabel())
          .fontSize(10)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(5)
          .padding({ left: 6, right: 6, top: 1, bottom: 1 })
        Text(record.title)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(Formatters.dateTime(record.ts))
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')

      if (record.detail) {
        Text(record.detail)
          .fontSize(11)
          .lineHeight(16)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      Row({ space: 6 }) {
        Text(record.deviceName)
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
        Text('·')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
        Text(`SHA-256 ${Formatters.shortHash(record.hash)}`)
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor($r('app.color.text_muted'))
          .layoutWeight(1)
          .maxLines(1)
      }
      .width('100%')

      if (!last) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))
          .margin({ top: 4 })
      }
    }
    .width('100%')
    .padding({ top: 10, bottom: 10 })
  }

  build() {
    Column() {
      DetailHeader({
        title: '审计日志',
        subtitle: `${this.store.auditLogs.length} 条 · SHA-256 哈希链`,
        rightLabel: '清空',
        onBack: () => this.getUIContext().getRouter().back(),
        onRight: () => this.confirmClear()
      })

      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 10 }) {
            Column() {
              Image($r('app.media.ic_shield'))
                .width(18)
                .height(18)
                .fillColor($r('app.color.action_primary_fg'))
            }
            .width(38)
            .height(38)
            .borderRadius(12)
            .backgroundColor($r('app.color.action_primary_bg'))
            .justifyContent(FlexAlign.Center)

            Column({ space: 2 }) {
              Text(!this.chainChecked ? '正在校验哈希链…' : (this.chainOk ? '哈希链完整' : '哈希链校验异常'))
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(!this.chainChecked ? $r('app.color.text_secondary') :
                  (this.chainOk ? $r('app.color.text_primary') : $r('app.color.dot_danger')))
              Text('每条记录绑定上一条哈希；本地保留 30 天，卸载即销毁')
                .fontSize(10)
                .lineHeight(15)
                .fontColor($r('app.color.text_secondary'))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })

          if (this.store.auditLogs.length === 0) {
            Column() {
              EmptyHint({ title: '暂无审计记录', desc: '配对、派活、审批与急停都会写入本地哈希链' })
            }
            .width('100%')
            .padding(20)
            .borderRadius(16)
            .backgroundColor($r('app.color.bg_surface'))
            .border({ width: 0.5, color: $r('app.color.border_subtle') })
          } else {
            Column() {
              ForEach(this.store.auditLogs, (record: AuditRecord, index: number) => {
                this.logRow(record, index === this.store.auditLogs.length - 1)
              }, (record: AuditRecord) => record.id)
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .borderRadius(16)
            .backgroundColor($r('app.color.bg_surface'))
            .border({ width: 0.5, color: $r('app.color.border_subtle') })
          }

          Text('审计日志不包含任务指令正文、本地文件内容与截图，仅记录动作类型、目标与哈希摘要。')
            .fontSize(10)
            .lineHeight(16)
            .fontColor($r('app.color.text_muted'))
            .width('100%')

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
