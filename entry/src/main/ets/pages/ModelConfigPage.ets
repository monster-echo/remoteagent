import { promptAction } from '@kit.ArkUI';
import { Layout } from '../common/Layout';
import { findEngine, MODEL_ENGINES } from '../common/ModelCatalog';
import { ModelEngineId, ModelEngineOption } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { PrimaryButton, StatusDot } from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

/** P05 模型引擎配置：官方托管 / DeepSeek BYOK / OpenAI 兼容 / Ollama。 */
@Entry
@ComponentV2
struct ModelConfigPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local engineId: ModelEngineId = 'deepseek';
  @Local baseUrl: string = '';
  @Local modelId: string = '';
  @Local apiKey: string = '';
  @Local showKey: boolean = false;
  @Local saving: boolean = false;

  aboutToAppear(): void {
    const settings = this.store.settings;
    this.engineId = settings.modelEngine;
    this.baseUrl = settings.modelBaseUrl;
    this.modelId = settings.modelId;
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (_e) {
      // best-effort
    }
  }

  private selected(): ModelEngineOption {
    return findEngine(this.engineId);
  }

  /** 当前选中的引擎是否已有可用密钥（密钥按服务商隔离）。 */
  private keyAvailable(): boolean {
    return this.store.modelKeyConfigured() && this.store.settings.modelEngine === this.engineId;
  }

  private selectEngine(option: ModelEngineOption): void {
    if (this.engineId === option.id) return;
    this.engineId = option.id;
    this.baseUrl = option.defaultBaseUrl;
    this.modelId = option.defaultModelId;
    this.apiKey = '';
    this.showKey = false;
  }

  private async save(): Promise<void> {
    if (this.saving) return;
    const option = this.selected();
    if (option.providerMode === 'byok' && option.requiresKey &&
      !this.keyAvailable() && this.apiKey.trim().length === 0) {
      this.toast('请填入该模型服务的 API Key');
      return;
    }
    if (option.providerMode === 'byok' && this.baseUrl.trim().length === 0) {
      this.toast('请填写 Base URL');
      return;
    }
    if (option.providerMode === 'byok' && this.modelId.trim().length === 0) {
      this.toast('请填写模型 ID');
      return;
    }
    this.saving = true;
    try {
      await this.store.saveModelConfig(
        option.id,
        this.baseUrl.trim(),
        this.modelId.trim(),
        this.apiKey.trim()
      );
      this.saving = false;
      this.apiKey = '';
      this.toast('模型配置已保存');
      this.getUIContext().getRouter().back();
    } catch (_e) {
      this.saving = false;
      this.toast('密钥加密失败：当前设备 HUKS 不可用，请稍后重试');
    }
  }

  @Builder
  engineRow(option: ModelEngineOption, index: number, last: boolean) {
    Column() {
      Row({ space: 10 }) {
        Row()
          .width(18)
          .height(18)
          .borderRadius(9)
          .border({
            width: this.engineId === option.id ? 5 : 1.5,
            color: this.engineId === option.id ? $r('app.color.action_primary_bg') : $r('app.color.border_subtle')
          })

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text(option.name)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            if (option.providerMode === 'official') {
              Text('免 Key')
                .fontSize(9)
                .fontColor($r('app.color.text_secondary'))
                .backgroundColor($r('app.color.fill_subtle'))
                .borderRadius(5)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            }
          }
          Text(option.subtitle)
            .fontSize(10)
            .lineHeight(15)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .onClick(() => this.selectEngine(option))

      if (!last) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))
          .margin({ left: 42 })
      }
    }
    .width('100%')
  }

  @Builder
  fieldLabel(label: string, caption: string) {
    Column({ space: 2 }) {
      Text(label)
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
      if (caption) {
        Text(caption)
          .fontSize(10)
          .lineHeight(15)
          .fontColor($r('app.color.text_muted'))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  configFields() {
    if (this.selected().providerMode === 'byok') {
      Column({ space: 10 }) {
        this.fieldLabel('Base URL', '仅支持 OpenAI 兼容的 /chat/completions 端点')
        TextInput({ text: this.baseUrl, placeholder: this.selected().defaultBaseUrl })
          .width('100%')
          .height(44)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_muted'))
          .backgroundColor($r('app.color.bg_surface'))
          .borderRadius(12)
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.baseUrl = value;
          })

        this.fieldLabel('模型 ID', '例如 deepseek-chat / gpt-4o-mini / qwen2.5:7b')
        TextInput({ text: this.modelId, placeholder: this.selected().defaultModelId })
          .width('100%')
          .height(44)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_muted'))
          .backgroundColor($r('app.color.bg_surface'))
          .borderRadius(12)
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
          .padding({ left: 12, right: 12 })
          .onChange((value: string) => {
            this.modelId = value;
          })

        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('API Key')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
            Text(this.selected().keyHint)
              .fontSize(10)
              .lineHeight(15)
              .fontColor($r('app.color.text_muted'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text(this.keyAvailable() ? '已配置（留空不修改）' : '未配置')
            .fontSize(10)
            .fontColor(this.keyAvailable() ? $r('app.color.dot_online') : $r('app.color.text_muted'))
        }
        .width('100%')

        Row({ space: 8 }) {
          TextInput({
            text: this.apiKey,
            placeholder: this.keyAvailable() ? '••••••••  已安全存储' : 'sk-...'
          })
            .layoutWeight(1)
            .height(44)
            .type(this.showKey ? InputType.Normal : InputType.Password)
            .fontSize(13)
            .fontColor($r('app.color.text_primary'))
            .placeholderColor($r('app.color.text_muted'))
            .backgroundColor($r('app.color.bg_surface'))
            .borderRadius(12)
            .border({ width: 0.5, color: $r('app.color.border_subtle') })
            .padding({ left: 12, right: 12 })
            .onChange((value: string) => {
              this.apiKey = value;
            })
          Button(this.showKey ? '隐藏' : '显示')
            .height(44)
            .fontSize(12)
            .fontColor($r('app.color.text_primary'))
            .backgroundColor($r('app.color.fill_subtle'))
            .borderRadius(12)
            .padding({ left: 14, right: 14 })
            .onClick(() => {
              this.showKey = !this.showKey;
            })
        }
        .width('100%')

        if (this.keyAvailable()) {
          Row({ space: 6 }) {
            Image($r('app.media.ic_key'))
              .width(13)
              .height(13)
              .fillColor($r('app.color.text_muted'))
            Text('密钥由 HUKS 加密，仅本机可解；清除后需要重新填写')
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
              .layoutWeight(1)
            Text('清除')
              .fontSize(11)
              .fontColor($r('app.color.dot_danger'))
              .onClick(() => {
                this.store.clearModelKey();
                this.toast('已清除本地密钥');
              })
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding(14)
      .borderRadius(16)
      .backgroundColor($r('app.color.bg_elevated'))
    } else {
      Row({ space: 8 }) {
        StatusDot({ tone: 'online' })
        Text('官方托管模型自动路由，无需填写 Key；免费版每日 5 次，Pro 不限次。')
          .fontSize(11)
          .lineHeight(17)
          .fontColor($r('app.color.text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .padding(14)
      .borderRadius(14)
      .backgroundColor($r('app.color.online_soft'))
    }
  }

  build() {
    Column() {
      DetailHeader({
        title: '模型引擎',
        subtitle: 'BYOK 零差价 · 密钥仅存 HUKS',
        onBack: () => this.getUIContext().getRouter().back()
      })

      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 8 }) {
            Image($r('app.media.ic_info'))
              .width(14)
              .height(14)
              .fillColor($r('app.color.text_muted'))
            Text('任务规划在你的电脑端完成，手机只负责下发指令与审批；模型选择会同步到电脑端。')
              .fontSize(11)
              .lineHeight(17)
              .fontColor($r('app.color.text_secondary'))
              .layoutWeight(1)
          }
          .width('100%')

          Column() {
            ForEach(MODEL_ENGINES, (option: ModelEngineOption, index: number) => {
              this.engineRow(option, index, index === MODEL_ENGINES.length - 1)
            }, (option: ModelEngineOption) => option.id)
          }
          .width('100%')
          .borderRadius(16)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
          .clip(true)

          this.configFields()

          PrimaryButton({
            label: this.saving ? '正在保存…' : '保存并同步到电脑端',
            busy: this.saving,
            onTap: () => this.save()
          })

          Column({ space: 4 }) {
            Text('安全说明')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary'))
            Text(`• API Key 使用 HUKS AES-256-GCM 加密后存储，不写入日志、不上传服务器。\n` +
              `• 官方托管模式仅转发脱敏后的任务意图，本地文件内容仍由电脑端沙箱处理。\n` +
              `• 切换到其他服务商时，旧密钥不会随请求发送。`)
              .fontSize(10)
              .lineHeight(17)
              .fontColor($r('app.color.text_muted'))
          }
          .width('100%')
          .padding(14)
          .borderRadius(14)
          .backgroundColor($r('app.color.bg_surface'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
          .alignItems(HorizontalAlign.Start)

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
