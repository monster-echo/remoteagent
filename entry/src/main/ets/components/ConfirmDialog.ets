/** 通用二次确认弹窗（抹除数据 / 吊销证书 / 高危退出）。 */
@ComponentV2
export struct ConfirmDialog {
  @Param title: string = '';
  @Param message: string = '';
  @Param confirmLabel: string = '确认';
  @Param cancelLabel: string = '取消';
  @Param danger: boolean = false;
  @Param onConfirm: () => void = () => {};
  @Param onCancel: () => void = () => {};

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.overlay_scrim'))
        .onClick(() => this.onCancel())

      Column() {
        Column({ space: 8 }) {
          Text(this.title)
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .textAlign(TextAlign.Center)
          Text(this.message)
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 22, bottom: 18 })

        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))

        Row() {
          Button(this.cancelLabel)
            .layoutWeight(1)
            .height(46)
            .fontSize(15)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor(Color.Transparent)
            .borderRadius(0)
            .onClick(() => this.onCancel())

          Row()
            .width(0.5)
            .height(46)
            .backgroundColor($r('app.color.divider'))

          Button(this.confirmLabel)
            .layoutWeight(1)
            .height(46)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.danger ? $r('app.color.dot_danger') : $r('app.color.text_primary'))
            .backgroundColor(Color.Transparent)
            .borderRadius(0)
            .onClick(() => this.onConfirm())
        }
        .width('100%')
      }
      .width('86%')
      .constraintSize({ maxWidth: 360 })
      .borderRadius(22)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .clip(true)
    }
    .width('100%')
    .height('100%')
  }
}
