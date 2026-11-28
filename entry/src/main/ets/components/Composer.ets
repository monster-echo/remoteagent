import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { VoiceInputService } from '../services/VoiceInputService';

/**
 * 悬浮毛玻璃输入胶囊：文字 + 端侧实时语音。
 *
 * 语音不可用时绝不伪造转写：提示用户直接输入，避免「说了话却填了预设文本」。
 */
@ComponentV2
export struct Composer {
  @Param placeholder: string = '输入指令，或轻触麦克风说话…';
  @Param onSend: (text: string) => void = (_text: string) => {};
  @Local text: string = '';
  @Local listening: boolean = false;
  @Local levels: number[] = [8, 8, 8, 8, 8, 8];
  @Local voiceCaption: string = '';
  private waveTimer: number = -1;
  private autoSendTimer: number = -1;

  aboutToDisappear(): void {
    VoiceInputService.stop();
    this.stopWave();
    if (this.autoSendTimer >= 0) {
      clearTimeout(this.autoSendTimer);
      this.autoSendTimer = -1;
    }
    VoiceInputService.clearCallbacks();
  }

  private startWave(): void {
    this.stopWave();
    this.waveTimer = setInterval(() => {
      const next: number[] = [];
      for (let i = 0; i < 6; i++) {
        next.push(5 + Math.floor(Math.random() * 14));
      }
      this.levels = next;
    }, 220);
  }

  private stopWave(): void {
    if (this.waveTimer >= 0) {
      clearInterval(this.waveTimer);
      this.waveTimer = -1;
    }
    this.levels = [8, 8, 8, 8, 8, 8];
  }

  private send(): void {
    const text = this.text.trim();
    if (text.length === 0) return;
    this.onSend(text);
    this.text = '';
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (_e) {
      // Toast best-effort
    }
  }

  private async toggleVoice(): Promise<void> {
    if (this.listening) {
      VoiceInputService.stop();
      this.listening = false;
      this.stopWave();
      this.voiceCaption = '';
      return;
    }
    this.listening = true;
    this.voiceCaption = '正在聆听…';
    this.startWave();
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const ok = await VoiceInputService.start(context, {
      onPartial: (text: string) => {
        this.voiceCaption = text;
      },
      onFinal: (text: string) => {
        this.listening = false;
        this.stopWave();
        this.voiceCaption = '';
        if (text.length === 0) return;
        this.text = text;
        this.toast(`已识别：${text.length > 18 ? `${text.substring(0, 18)}…` : text}`);
        if (this.autoSendTimer >= 0) clearTimeout(this.autoSendTimer);
        this.autoSendTimer = setTimeout(() => {
          this.autoSendTimer = -1;
          this.send();
        }, 320);
      },
      onError: (message: string) => {
        this.listening = false;
        this.stopWave();
        this.voiceCaption = '';
        if (message === 'mic_denied') {
          this.toast('需要麦克风权限才能语音派活，可在系统设置中开启');
        } else if (message === 'unsupported') {
          this.toast('当前设备不支持端侧语音识别，请直接输入指令');
        } else {
          this.toast('语音识别失败，请重试或直接输入');
        }
      }
    });
    if (!ok) {
      this.listening = false;
      this.stopWave();
      this.voiceCaption = '';
    }
  }

  @Builder
  wave() {
    Row({ space: 2.5 }) {
      ForEach(this.levels, (level: number, index: number) => {
        Row()
          .width(3)
          .height(level)
          .borderRadius(1.5)
          .backgroundColor($r('app.color.text_primary'))
          .animation({ duration: 180, curve: Curve.EaseOut })
      }, (level: number, index: number) => `${index}_${level}`)
    }
    .height(20)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Row({ space: 8 }) {
      if (this.listening) {
        Row({ space: 8 }) {
          this.wave()
          Text(this.voiceCaption ? this.voiceCaption : '正在聆听…')
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .layoutWeight(1)
        .padding({ left: 4 })
      } else {
        TextInput({ text: this.text, placeholder: this.placeholder })
          .layoutWeight(1)
          .height(38)
          .padding(0)
          .fontSize(14)
          .fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_muted'))
          .placeholderFont({ size: 14 })
          .backgroundColor(Color.Transparent)
          .caretColor($r('app.color.text_primary'))
          .enterKeyType(EnterKeyType.Send)
          .onChange((value: string) => {
            this.text = value;
          })
          .onSubmit(() => this.send())
      }

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_mic'))
          .width(18)
          .height(18)
          .fillColor(this.listening ? $r('app.color.action_primary_fg') : $r('app.color.text_primary'))
      }
      .width(38)
      .height(38)
      .backgroundColor(this.listening ? $r('app.color.action_primary_bg') : Color.Transparent)
      .accessibilityText('语音派活')
      .onClick(() => {
        this.toggleVoice();
      })

      Button({ type: ButtonType.Circle }) {
        Image($r('app.media.ic_arrow_up'))
          .width(18)
          .height(18)
          .fillColor($r('app.color.action_primary_fg'))
      }
      .width(38)
      .height(38)
      .backgroundColor($r('app.color.action_primary_bg'))
      .accessibilityText('发送指令')
      .opacity(this.text.trim().length > 0 || this.listening ? 1 : 0.45)
      .onClick(() => this.send())
    }
    .width('100%')
    .height(46)
    .padding({ left: 14, right: 6 })
    .borderRadius(23)
    .backgroundColor($r('app.color.bar_glass'))
    .backdropBlur(16)
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }
}
