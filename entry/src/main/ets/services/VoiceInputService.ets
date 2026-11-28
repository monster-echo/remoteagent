import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'RemoteVoice';
const SESSION_ID = 'remoteagent_voice_session';

export interface VoiceCallbacks {
  onPartial: (text: string) => void;
  onFinal: (text: string) => void;
  onError: (message: string) => void;
}

/**
 * 按住说话：Core Speech Kit 端侧实时中文识别。
 *
 * 音频不落盘、不上云：引擎以 recognitionMode=0 直接读取麦克风，结果只回传文本。
 * 模拟器/无语音服务设备上会返回 unsupported，UI 退回「直接输入」，不做假转写。
 */
export class VoiceInputService {
  private static engine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private static listening: boolean = false;
  private static callbacks: VoiceCallbacks | null = null;
  private static lastText: string = '';

  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.AI.SpeechRecognizer');
    } catch (_e) {
      return false;
    }
  }

  static async ensurePermission(context: common.UIAbilityContext): Promise<boolean> {
    const permission: Permissions = 'ohos.permission.MICROPHONE';
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const tokenId: number = context.applicationInfo.accessTokenId;
      const status = await atManager.checkAccessToken(tokenId, permission);
      if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) return true;
      const permissions: Permissions[] = [permission];
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      return result.authResults.length > 0 && result.authResults[0] === 0;
    } catch (_e) {
      return false;
    }
  }

  private static async ensureEngine(): Promise<boolean> {
    if (VoiceInputService.engine !== null) return true;
    if (!VoiceInputService.isSupported()) return false;
    const extraParams: Record<string, Object> = {
      'locate': 'CN',
      'recognizerMode': 'short'
    };
    const params: speechRecognizer.CreateEngineParams = {
      language: 'zh-CN',
      // Core Speech Kit 的 online 字段语义：1 = 端侧离线引擎（当前仅支持离线），不是联网。
      online: 1,
      extraParams: extraParams
    };
    try {
      const engine = await speechRecognizer.createEngine(params);
      VoiceInputService.engine = engine;
      const listener: speechRecognizer.RecognitionListener = {
        onStart: (sessionId: string, eventMessage: string) => {
          hilog.info(0x0001, TAG, 'onStart %{public}s', eventMessage);
        },
        onEvent: (sessionId: string, eventCode: number, eventMessage: string) => {
          hilog.debug(0x0001, TAG, 'onEvent %{public}d %{public}s', eventCode, eventMessage);
        },
        onResult: (sessionId: string, result: speechRecognizer.SpeechRecognitionResult) => {
          const text = result.result || '';
          if (!text) return;
          VoiceInputService.lastText = text;
          const cb = VoiceInputService.callbacks;
          if (cb === null) return;
          if (result.isFinal || result.isLast) {
            cb.onFinal(text);
          } else {
            cb.onPartial(text);
          }
        },
        onComplete: (sessionId: string, eventMessage: string) => {
          hilog.info(0x0001, TAG, 'onComplete %{public}s', eventMessage);
          VoiceInputService.listening = false;
        },
        onError: (sessionId: string, errorCode: number, errorMessage: string) => {
          hilog.warn(0x0001, TAG, 'onError %{public}d %{public}s', errorCode, errorMessage);
          VoiceInputService.listening = false;
          const cb = VoiceInputService.callbacks;
          if (cb !== null) cb.onError('speech_error');
        }
      };
      engine.setListener(listener);
      return true;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(0x0001, TAG, 'createEngine failed %{public}d %{public}s', err.code, err.message);
      return false;
    }
  }

  static async start(context: common.UIAbilityContext, callbacks: VoiceCallbacks): Promise<boolean> {
    if (VoiceInputService.listening) {
      VoiceInputService.stop();
    }
    VoiceInputService.callbacks = callbacks;
    VoiceInputService.lastText = '';
    const mic = await VoiceInputService.ensurePermission(context);
    if (!mic) {
      callbacks.onError('mic_denied');
      return false;
    }
    const ready = await VoiceInputService.ensureEngine();
    if (!ready || VoiceInputService.engine === null) {
      callbacks.onError('unsupported');
      return false;
    }
    try {
      const extraParams: Record<string, Object> = {
        'recognitionMode': 0,
        'vadEnd': 1200,
        'maxAudioDuration': 60000
      };
      const startParams: speechRecognizer.StartParams = {
        sessionId: SESSION_ID,
        audioInfo: {
          audioType: 'pcm',
          sampleRate: 16000,
          soundChannel: 1,
          sampleBit: 16
        },
        extraParams: extraParams
      };
      VoiceInputService.engine.startListening(startParams);
      VoiceInputService.listening = true;
      return true;
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(0x0001, TAG, 'startListening failed %{public}d %{public}s', err.code, err.message);
      callbacks.onError('start_failed');
      return false;
    }
  }

  /** 松手结束：交给 VAD/引擎收尾，最终结果仍会走 onFinal。 */
  static stop(): void {
    if (!VoiceInputService.listening || VoiceInputService.engine === null) return;
    try {
      VoiceInputService.engine.finish(SESSION_ID);
    } catch (_e) {
      // 引擎已结束会话时忽略
    }
    VoiceInputService.listening = false;
  }

  static isListening(): boolean {
    return VoiceInputService.listening;
  }

  static clearCallbacks(): void {
    VoiceInputService.callbacks = null;
  }
}
