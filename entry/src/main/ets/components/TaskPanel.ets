import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { VoiceInputService } from '../services/VoiceInputService';

/**
 * 工作台首屏的派发面板：输入、当前工作区与语音入口在同一个视觉单元内。
 * 任务内容始终由手机发给电脑端 DSH 执行；这里不做任何本地模拟。
 */
@ComponentV2
export struct TaskPanel {
  @Param onSend: (text: string) => void = (_text: string) => {};
  @Local text: string = '';
  @Local listening: boolean = false;

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (_e) {
      // best effort
    }
  }

  private send(): void {
    const value = this.text.trim();
    if (value.length === 0) return;
    this.onSend(value);
    this.text = '';
  }

  private async toggleVoice(): Promise<void> {
    if (this.listening) {
      VoiceInputService.stop();
      this.listening = false;
      return;
    }
    this.listening = true;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const ok = await VoiceInputService.start(context, {
      onPartial: (_text: string) => {},
      onFinal: (text: string) => {
        this.listening = false;
        if (text.length > 0) {
          this.text = text;
          this.toast('已转写，可编辑后派发');
        }
      },
      onError: (message: string) => {
        this.listening = false;
        if (message === 'mic_denied') this.toast('需要麦克风权限才能语音派活');
        else this.toast('语音识别失败，请直接输入');
      }
    });
    if (!ok) {
      this.listening = false;
      this.toast('当前设备不支持语音识别，请直接输入');
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('派发任务')
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Blank()
        Text('DSH')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')

      TextArea({
        placeholder: '想让电脑做什么？描述目标，DSH 将在当前工作区执行。',
        text: this.text
      })
        .width('100%')
        .height(96)
        .padding(10)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_muted'))
        .backgroundColor($r('app.color.bg_elevated'))
        .borderRadius(12)
        .onChange((value: string) => {
          this.text = value;
        })

      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.ic_mic'))
            .width(16)
            .height(16)
            .fillColor(this.listening ? $r('app.color.dot_danger') : $r('app.color.text_secondary'))
        }
        .width(34)
        .height(34)
        .backgroundColor($r('app.color.fill_subtle'))
        .accessibilityText(this.listening ? '停止语音输入' : '语音派发任务')
        .onClick(() => {
          this.toggleVoice();
        })

        Text('DSH 在当前工作区执行')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button('派发')
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.action_primary_fg'))
          .backgroundColor($r('app.color.action_primary_bg'))
          .borderRadius(17)
          .padding({ left: 16, right: 16 })
          .enabled(this.text.trim().length > 0)
          .opacity(this.text.trim().length > 0 ? 1 : 0.4)
          .onClick(() => this.send())
      }
      .width('100%')
    }
    .width('100%')
    .padding(14)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .alignItems(HorizontalAlign.Start)
  }
}
