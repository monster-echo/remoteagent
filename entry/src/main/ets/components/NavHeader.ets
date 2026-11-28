/** 页面通用头部：Tab 大标题 / 详情返回标题。 */
@ComponentV2
export struct TabHeader {
  @Param title: string = '';
  @Param encrypting: boolean = false;
  @Param onLock: () => void = () => {};
  @BuilderParam trailing: () => void = this.emptyTrailing;

  @Builder
  emptyTrailing() {
  }

  build() {
    Row({ space: 8 }) {
      Row({ space: 7 }) {
        Text(this.title)
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .letterSpacing(-0.4)

        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_lock'))
            .width(14)
            .height(14)
            .fillColor($r('app.color.text_secondary'))
        }
        .width(32)
        .height(32)
        .backgroundColor(Color.Transparent)
        .accessibilityText('端到端加密说明')
        .opacity(this.encrypting ? 0.45 : 1)
        .animation({
          duration: 1200,
          curve: Curve.EaseInOut,
          iterations: -1,
          playMode: PlayMode.Alternate
        })
        .onClick(() => this.onLock())
      }
      .alignItems(VerticalAlign.Center)

      Blank()

      this.trailing()
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct DetailHeader {
  @Param title: string = '';
  @Param subtitle: string = '';
  @Param rightLabel: string = '';
  @Param onBack: () => void = () => {};
  @Param onRight: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_chevron_left'))
          .width(16)
          .height(16)
          .fillColor($r('app.color.text_primary'))
      }
      .width(36)
      .height(36)
      .backgroundColor($r('app.color.bg_elevated'))
      .border({ width: 0.8, color: $r('app.color.border_subtle') })
      .accessibilityText('返回')
      .onClick(() => this.onBack())

      Column({ space: 1 }) {
        Text(this.title)
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle) {
          Text(this.subtitle)
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.rightLabel) {
        Button(this.rightLabel)
          .height(32)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.bg_elevated'))
          .borderRadius(16)
          .padding({ left: 12, right: 12 })
          .onClick(() => this.onRight())
      }
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
    .alignItems(VerticalAlign.Center)
  }
}
