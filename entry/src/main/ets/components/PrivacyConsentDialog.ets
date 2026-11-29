import { BrandMark } from './BrandMark';

/** 华为应用市场合规首启弹窗：独立同意按钮、协议可点、拒绝即退出。 */
@ComponentV2
export struct PrivacyConsentDialog {
  @Param onAccept: () => void = () => {};
  @Param onDecline: () => void = () => {};
  @Param onOpenDoc: (docType: string) => void = (_docType: string) => {};

  build() {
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
            Text('把任务交给你的电脑')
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

          Text('1. 任务只发送给你自己的电脑；手机与电脑之间使用端到端加密，中继只转发密文。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))

          Text('2. 麦克风仅在你按住说话时使用，相机仅用于扫码配对；不读取通讯录、相册或位置。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))

          Text('3. 设备令牌与配对密钥保存在系统安全区，不上传、不明文落盘。')
            .fontSize(13)
            .lineHeight(20)
            .fontColor($r('app.color.text_secondary'))

          Row({ space: 4 }) {
            Text('继续即表示你已阅读并同意')
              .fontSize(12)
              .fontColor($r('app.color.text_muted'))
            Text('《用户协议》')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .onClick(() => this.onOpenDoc('agreement'))
            Text('与')
              .fontSize(12)
              .fontColor($r('app.color.text_muted'))
            Text('《隐私政策》')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .onClick(() => this.onOpenDoc('privacy'))
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .borderRadius(12)
        .backgroundColor($r('app.color.bg_elevated'))
        .alignItems(HorizontalAlign.Start)

        Row({ space: 12 }) {
          Button('退出')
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
          .width('100%')
        
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 24, bottom: 24 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
  }
}
