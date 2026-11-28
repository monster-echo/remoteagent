import { BrandMark } from './BrandMark';

/** 华为应用市场合规首启弹窗：独立同意按钮、协议可点、拒绝即退出。 */
@ComponentV2
export struct PrivacyConsentDialog {
  @Param onAccept: () => void = () => {};
  @Param onDecline: () => void = () => {};
  @Param onOpenDoc: (docType: string) => void = (_docType: string) => {};

  build() {
    Stack() {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.overlay_scrim'))
        .backdropBlur(10)

      Scroll() {
        Column() {
          Column({ space: 16 }) {
            Row({ space: 10 }) {
          BrandMark({ markSize: 38 })
          Column({ space: 2 }) {
            Text('欢迎使用随手派')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text('隐私优先的跨端 AI 遥控工作台')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Column({ space: 10 }) {
          Text('隐私与权限说明')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))

          Text('1. 所有指令与产物均使用 AES-256-GCM 端到端加密，云中继只转发密文，不存储任务正文、文件与截图。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))

          Text('2. 麦克风仅在按住语音派活时调用，音频端侧实时转写、即刻销毁；相机仅用于扫码配对。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))

          Text('3. 设备私钥与 BYOK API Key 仅存于鸿蒙 HUKS 硬件加密区，不会明文落盘或上传。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))

          Text() {
            Span('点击阅读并同意 ')
            Span('《用户协议》')
              .fontColor($r('app.color.text_primary'))
              .fontWeight(FontWeight.Medium)
              .onClick(() => this.onOpenDoc('agreement'))
            Span(' 与 ')
            Span('《隐私政策》')
              .fontColor($r('app.color.text_primary'))
              .fontWeight(FontWeight.Medium)
              .onClick(() => this.onOpenDoc('privacy'))
          }
          .fontSize(13)
          .lineHeight(20)
          .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .padding(14)
        .borderRadius(12)
        .backgroundColor($r('app.color.bg_elevated'))
        .alignItems(HorizontalAlign.Start)

        Row({ space: 12 }) {
          Button('不同意并退出')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor($r('app.color.fill_subtle'))
            .borderRadius(22)
            .onClick(() => this.onDecline())

          Button('同意并继续')
            .layoutWeight(1)
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.action_primary_fg'))
            .backgroundColor($r('app.color.action_primary_bg'))
            .borderRadius(22)
            .onClick(() => this.onAccept())
        }
            .width('100%')
          }
          .width('90%')
          .constraintSize({ maxWidth: 460 })
          .padding(22)
          .borderRadius(22)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
        }
        .width('100%')
        .padding({ top: 16, bottom: 16 })
        .justifyContent(FlexAlign.Center)
      }
      .align(Alignment.Top)
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }
}
