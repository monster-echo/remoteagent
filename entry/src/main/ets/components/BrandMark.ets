import { AppConstants } from '../common/Constants';

/** 纯单色品牌标记：黑色方块 + 白色派活闪电，明暗主题随资源反转。 */
@ComponentV2
export struct BrandMark {
  @Param markSize: number = 32;
  @Param showName: boolean = false;
  @Param compact: boolean = false;
  @Param onTap: () => void = () => {};

  build() {
    Row({ space: 10 }) {
      Column() {
        Image($r('app.media.ic_brand'))
          .width(this.markSize * 0.58)
          .height(this.markSize * 0.58)
          .fillColor($r('app.color.action_primary_fg'))
      }
      .width(this.markSize)
      .height(this.markSize)
      .borderRadius(this.markSize * 0.28)
      .backgroundColor($r('app.color.action_primary_bg'))
      .justifyContent(FlexAlign.Center)

      if (this.showName && !this.compact) {
        Column({ space: 1 }) {
          Text(AppConstants.APP_NAME)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(AppConstants.APP_NAME_EN)
            .fontSize(10)
            .letterSpacing(0.4)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
      }
    }
    .accessibilityText('随手派 RemoteAgent')
    .onClick(() => this.onTap())
  }
}
