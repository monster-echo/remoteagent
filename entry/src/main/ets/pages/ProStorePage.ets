import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { AppConstants } from '../common/Constants';
import { Layout } from '../common/Layout';
import { LegalDocParams } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { DEFAULT_IAP_PRODUCTS, IapActionResult, IapProductDisplay, IapService } from '../services/IapService';
import { PrimaryButton, StatusDot } from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

/** P06 Pro 会员：自动续期订阅 + 恢复购买 + 会员服务协议。 */
@Entry
@ComponentV2
struct ProStorePage {
  @Local store: AppStore = AppStore.getInstance();
  @Local products: IapProductDisplay[] = DEFAULT_IAP_PRODUCTS;
  @Local selected: number = 1;
  @Local busy: boolean = false;
  @Local priceKnown: boolean = false;
  @Local iapSupported: boolean = IapService.isSupported();

  aboutToAppear(): void {
    if (!this.iapSupported) return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    IapService.checkEnvironment(context).then((ok) => {
      if (!ok) {
        this.iapSupported = false;
        return;
      }
      IapService.queryProducts(context).then((catalog) => {
        this.products = catalog.items;
        this.priceKnown = catalog.fromStore;
      });
    });
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2200 });
    } catch (_e) {
      // best-effort
    }
  }

  private openLegal(docType: string): void {
    const params: LegalDocParams = { docType: docType };
    this.getUIContext().getRouter().pushUrl({ url: 'pages/LegalDocPage', params: params });
  }

  private selectedProduct(): IapProductDisplay {
    if (this.selected >= 0 && this.selected < this.products.length) return this.products[this.selected];
    return DEFAULT_IAP_PRODUCTS[0];
  }

  private buyLabel(): string {
    if (this.busy) return '正在拉起华为收银台…';
    if (this.store.isPro) return 'Pro 会员已激活';
    if (!this.iapSupported) return '当前环境暂不支持应用内购买';
    return `立即开通 · ${this.selectedProduct().priceText}`;
  }

  private async buy(): Promise<void> {
    if (this.busy) return;
    if (this.store.isPro) {
      this.toast('你已是 Pro 会员');
      return;
    }
    if (!this.iapSupported) {
      this.toast('请通过华为应用市场安装后使用应用内购买');
      return;
    }
    this.busy = true;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const result: IapActionResult = await IapService.purchase(context, this.selectedProduct());
    this.busy = false;
    if (result.success) {
      this.store.applyProTier(result.tier, result.expireAt);
      this.toast(result.message);
    } else {
      this.toast(result.message);
    }
  }

  private async restore(): Promise<void> {
    if (this.busy) return;
    if (!this.iapSupported) {
      this.toast('当前设备不支持应用内购买');
      return;
    }
    this.busy = true;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const result = await IapService.restorePurchases(context);
    this.busy = false;
    if (result.success) {
      this.store.applyProTier(result.tier, result.expireAt);
    }
    this.toast(result.message);
  }

  @Builder
  heroCard() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Column() {
          Image($r('app.media.ic_pro'))
            .width(22)
            .height(22)
            .fillColor($r('app.color.action_primary_fg'))
        }
        .width(46)
        .height(46)
        .borderRadius(14)
        .backgroundColor($r('app.color.action_primary_bg'))
        .justifyContent(FlexAlign.Center)

        Column({ space: 3 }) {
          Text(this.store.isPro ? '随手派 Pro 已激活' : '让你的电脑在口袋里待命')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(this.store.isPro ? '权益已绑定当前华为账号' : '无限派活 · 五台电脑 · 全套 MCP')
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      Row({ space: 6 }) {
        StatusDot({ tone: 'online' })
        Text('端到端加密、目录沙箱、高危审批与急停永久免费')
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
      }
      .width('100%')
      .padding({ top: 6 })
    }
    .width('100%')
    .padding(18)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  @Builder
  benefitRow(title: string, free: string, pro: string, note: string) {
    Column() {
      Row({ space: 10 }) {
        Text(title)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text(free)
          .fontSize(11)
          .fontColor($r('app.color.text_muted'))
        Text('→')
          .fontSize(11)
          .fontColor($r('app.color.text_muted'))
        Text(pro)
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')
      .padding({ top: 10, bottom: 10 })

      if (note) {
        Text(note)
          .fontSize(10)
          .lineHeight(15)
          .fontColor($r('app.color.text_muted'))
          .width('100%')
          .margin({ bottom: 8 })
      }
      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor($r('app.color.divider'))
    }
    .width('100%')
  }

  @Builder
  planCard(product: IapProductDisplay, index: number, last: boolean) {
    Row({ space: 10 }) {
      Row()
        .width(18)
        .height(18)
        .borderRadius(9)
        .border({
          width: this.selected === index ? 5 : 1.5,
          color: this.selected === index ? $r('app.color.action_primary_bg') : $r('app.color.border_subtle')
        })

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(product.title)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          if (product.badge) {
            Text(product.badge)
              .fontSize(9)
              .fontColor($r('app.color.action_primary_fg'))
              .backgroundColor($r('app.color.action_primary_bg'))
              .borderRadius(6)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          }
        }
        Text(product.description)
          .fontSize(10)
          .lineHeight(15)
          .fontColor($r('app.color.text_secondary'))
          .maxLines(2)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column({ space: 1 }) {
        Text(product.priceText)
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        if (product.originalPriceText && product.tier === 'pro_yearly') {
          Text(product.originalPriceText)
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
            .decoration({ type: TextDecorationType.LineThrough, color: $r('app.color.text_muted') })
        }
      }
      .alignItems(HorizontalAlign.End)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .onClick(() => {
      this.selected = index;
    })
  }

  build() {
    Column() {
      DetailHeader({
        title: '随手派 Pro',
        subtitle: this.iapSupported ? '华为应用内支付 · 自动续期订阅' : '当前环境未连接华为支付',
        rightLabel: '恢复购买',
        onBack: () => this.getUIContext().getRouter().back(),
        onRight: () => this.restore()
      })

      Scroll() {
        Column({ space: 14 }) {
          this.heroCard()

          Row() {
            Text('免费与 Pro 权益对比')
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
            Blank()
            Text('安全能力不设付费墙')
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
          }
          .width('100%')

          Column() {
            this.benefitRow('绑定电脑数量', '1 台', '5 台', '公司电脑 + 家中电脑同时在线')
            this.benefitRow('官方模型每日任务', '5 次', '无限次', 'BYOK / Ollama 不限次且永久免费')
            this.benefitRow('自动化任务', '运行 / 暂停', '已支持', '由电脑端 DeepSeek Harness Schedule 管理')
            this.benefitRow('MCP 扩展与产物回传', '基础', '全套', '产物与高清截图加密回传，单文件额度以任务页提示为准')
            Column() {
              Row({ space: 10 }) {
                Text('端到端加密 / 沙箱 / 审批 / 急停')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
                Blank()
                Text('全量开放')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.dot_online'))
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 14, right: 14 })
          .borderRadius(16)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })

          if (!this.store.isPro) {
            Column() {
              ForEach(this.products, (product: IapProductDisplay, index: number) => {
                this.planCard(product, index, index === this.products.length - 1)
              }, (product: IapProductDisplay) => product.productId)
            }
            .width('100%')
            .borderRadius(16)
            .backgroundColor($r('app.color.bg_surface'))
            .border({ width: 0.5, color: $r('app.color.border_subtle') })
            .clip(true)

            if (!this.priceKnown) {
              Text('价格以华为应用市场收银台为准；当前展示为本地参考价。')
                .fontSize(10)
                .lineHeight(15)
                .fontColor($r('app.color.text_muted'))
                .width('100%')
            }

            PrimaryButton({
              label: this.buyLabel(),
              busy: this.busy,
              isEnabled: this.iapSupported,
              onTap: () => this.buy()
            })
          } else {
            Column({ space: 4 }) {
              Text('Pro 权益已生效')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
              Text('可绑定 5 台电脑与更多工作区；自动化由电脑端 DSH 执行。')
                .fontSize(11)
                .lineHeight(17)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .padding(16)
            .borderRadius(14)
            .backgroundColor($r('app.color.online_soft'))
            .alignItems(HorizontalAlign.Start)
          }

          Row({ space: 14 }) {
            Text('会员服务协议')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .onClick(() => this.openLegal('vip-terms'))
            Text('用户协议')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .onClick(() => this.openLegal('agreement'))
            Text('隐私政策')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
              .onClick(() => this.openLegal('privacy'))
            Blank()
            Text('恢复购买')
              .fontSize(11)
              .fontColor($r('app.color.text_primary'))
              .onClick(() => this.restore())
          }
          .width('100%')
          .padding({ top: 6, bottom: 6 })

          Text(`订阅由华为应用内支付（IAP Kit）结算，可在华为账号中心随时管理或取消。恢复购买需登录购买时的华为账号。客服邮箱：${AppConstants.SUPPORT_EMAIL}`)
            .fontSize(10)
            .lineHeight(16)
            .fontColor($r('app.color.text_muted'))
            .width('100%')

          Row().height(24)
        }
        .width('100%')
        .constraintSize({ maxWidth: Layout.readingMax(this.store.currentBreakpoint) })
        .padding({ left: Layout.gutter(this.store.currentBreakpoint), right: Layout.gutter(this.store.currentBreakpoint), top: 6 })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: Layout.readingMax(this.store.currentBreakpoint) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.bg_canvas'))
  }
}
