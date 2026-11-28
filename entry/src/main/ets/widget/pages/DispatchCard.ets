const storage = new LocalStorage();

/**
 * 「随手派 · 一键派活」桌面卡片（2×2 / 2×4 自适应）。
 *
 * 卡片自身不取数、不发网络请求；所有文案来自 FormBindingData。
 * 点击快捷胶囊通过 postCardAction 唤起 EntryAbility，带 templateId 直达计划预览。
 */
@Entry(storage)
@Component
struct DispatchCard {
  @LocalStorageProp('deviceName') deviceName: string = '未配对电脑';
  @LocalStorageProp('deviceStatus') deviceStatus: string = '离线';
  @LocalStorageProp('taskTitle') taskTitle: string = '暂无进行中的任务';
  @LocalStorageProp('progress') progress: number = 0;
  @LocalStorageProp('statusText') statusText: string = '空闲就绪';
  @LocalStorageProp('quick1') quick1: string = '清理下载';
  @LocalStorageProp('quick2') quick2: string = '汇总邮件';
  @LocalStorageProp('quick3') quick3: string = '构建巡检';

  private online(): boolean {
    return this.deviceStatus.indexOf('离线') < 0;
  }

  @Builder
  quickButton(label: string, templateId: string) {
    Button(label)
      .layoutWeight(1)
      .height(28)
      .fontSize(10)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.action_primary_fg'))
      .backgroundColor($r('app.color.action_primary_bg'))
      .borderRadius(14)
      .onClick(() => {
        postCardAction(this, {
          action: 'router',
          abilityName: 'EntryAbility',
          params: {
            menuCode: 'dispatch',
            templateId: templateId
          }
        });
      })
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 7 }) {
        Column() {
          Image($r('app.media.ic_brand'))
            .width(13)
            .height(13)
            .fillColor($r('app.color.action_primary_fg'))
        }
        .width(24)
        .height(24)
        .borderRadius(7)
        .backgroundColor($r('app.color.action_primary_bg'))
        .justifyContent(FlexAlign.Center)

        Column({ space: 1 }) {
          Text(this.deviceName)
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.deviceStatus)
            .fontSize(9)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.online() ? $r('app.color.dot_online') : $r('app.color.text_muted'))
      }
      .width('100%')

      Column({ space: 5 }) {
        Row({ space: 6 }) {
          Text(this.taskTitle)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(this.statusText)
            .fontSize(9)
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
            .width(`${Math.max(0, Math.min(100, this.progress))}%`)
            .height(2)
            .borderRadius(1)
            .backgroundColor($r('app.color.text_primary'))
        }
        .width('100%')
        .height(2)
      }
      .width('100%')
      .padding({ top: 2 })

      Row({ space: 6 }) {
        this.quickButton(this.quick1, 'clean')
        this.quickButton(this.quick2, 'mail')
        this.quickButton(this.quick3, 'build')
      }
      .width('100%')
      .margin({ top: 2 })
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor($r('app.color.bg_surface'))
    .borderRadius(18)
  }
}
