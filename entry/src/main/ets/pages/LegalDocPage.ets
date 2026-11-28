import { util } from '@kit.ArkTS';
import { Layout } from '../common/Layout';
import { LegalBlock, legalRawPath, navTitleFor, parseLegalMarkdown } from '../common/LegalMarkdown';
import { LegalDocParams } from '../common/Types';
import { AppConstants } from '../common/Constants';
import { AppStore } from '../services/AppStore';
import { DetailHeader } from '../components/NavHeader';

/** P06 法律文档页：协议正文随包内置，不依赖网络、不跳浏览器。 */
@Entry
@ComponentV2
struct LegalDocPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local docType: string = 'privacy';
  @Local blocks: LegalBlock[] = [];
  @Local loaded: boolean = false;

  aboutToAppear(): void {
    const params = this.getUIContext().getRouter().getParams() as LegalDocParams | undefined;
    if (params !== undefined && params.docType !== undefined) {
      this.docType = params.docType;
    }
    this.blocks = this.loadBlocks();
    this.loaded = true;
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private loadBlocks(): LegalBlock[] {
    try {
      const raw = getContext(this).resourceManager.getRawFileContentSync(legalRawPath(this.docType));
      const text = util.TextDecoder.create('utf-8').decodeToString(raw);
      return parseLegalMarkdown(text);
    } catch (_e) {
      return [{ kind: 'p', text: '文档内容缺失，请更新到最新版本。' }];
    }
  }

  @Builder
  blockRow(block: LegalBlock) {
    if (block.kind === 'h2') {
      Text(block.text)
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ top: 20, bottom: 4 })
    } else if (block.kind === 'h3') {
      Text(block.text)
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
        .margin({ top: 12, bottom: 2 })
    } else if (block.kind === 'li') {
      Row({ space: 8 }) {
        Text('•')
          .fontSize(14)
          .lineHeight(23)
          .fontColor($r('app.color.text_muted'))
        Text(block.text)
          .fontSize(14)
          .lineHeight(23)
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ top: 2, bottom: 2 })
    } else if (block.kind === 'gap') {
      Row().height(8)
    } else {
      Text(block.text)
        .fontSize(14)
        .lineHeight(23)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    }
  }

  build() {
    Column() {
      DetailHeader({
        title: navTitleFor(this.docType),
        subtitle: `随手派 RemoteAgent · 更新于 2026 年 11 月 28 日`,
        onBack: () => this.getUIContext().getRouter().back()
      })

      Scroll() {
        Row() {
          Column({ space: 2 }) {
            if (this.loaded) {
              ForEach(this.blocks, (block: LegalBlock, index: number) => {
                this.blockRow(block)
              }, (block: LegalBlock, index: number) => `${index}_${block.kind}`)
            }
            Text(`版本 ${AppConstants.VERSION_NAME} · ${AppConstants.ICP_LABEL}`)
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
              .width('100%')
              .margin({ top: 24, bottom: 28 })
          }
          .width('100%')
          .constraintSize({ maxWidth: Layout.readingMax(this.store.currentBreakpoint) })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ left: 20, right: 20, top: 8 })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_canvas'))
  }
}
