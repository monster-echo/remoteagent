import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { PairingService, ParsedPairing } from '../services/PairingService';
import { AppStore, PairOutcome } from '../services/AppStore';
import { PairedDevice } from '../common/Types';
import { Formatters } from '../common/Formatters';
import { PrimaryButton, StatusDot } from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

@ComponentV2
struct ConnectionCheckRow {
  @Param label: string = '';
  @Param value: string = '';
  @Param tone: string = 'online';

  build() {
    Row({ space: 8 }) {
      Row()
        .width(7)
        .height(7)
        .borderRadius(4)
        .backgroundColor(this.tone === 'online' ? $r('app.color.dot_online') : $r('app.color.dot_warning'))
      Text(this.label)
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
      Blank()
      Text(this.value)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
    }
    .width('100%')
    .height(32)
  }
}


/** Connect a real DeepSeek Harness PC through the RemoteAgent relay. */
@Entry
@ComponentV2
struct PairingPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local step: number = 0;
  @Local link: string = '';
  @Local parsed: ParsedPairing | null = null;
  @Local scanning: boolean = false;
  @Local pairing: boolean = false;
  @Local errorMessage: string = '';
  @Local boundDevice: PairedDevice | null = null;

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

  private async scan(): Promise<void> {
    if (this.scanning) return;
    this.scanning = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result = await scanBarcode.startScanForResult(context, options);
      this.scanning = false;
      if (result && result.originalValue) {
        this.link = result.originalValue;
        this.handlePayload(result.originalValue);
      }
    } catch (e) {
      this.scanning = false;
      const err = e as BusinessError;
      if (err.code !== undefined && err.code !== 0) this.toast('扫码未完成，可粘贴电脑端配对链接');
    }
  }

  private async paste(): Promise<void> {
    try {
      const board = pasteboard.getSystemPasteboard();
      const data = await board.getData();
      const text = data.getPrimaryText();
      if (text && text.length > 0) {
        this.link = text;
        this.handlePayload(text);
      } else {
        this.toast('剪贴板没有文本');
      }
    } catch (_e) {
      this.toast('无法读取剪贴板，请手动粘贴');
    }
  }

  private handlePayload(raw: string): void {
    const parsed = PairingService.parse(raw);
    if (!parsed.valid) {
      this.toast(parsed.message);
      return;
    }
    this.parsed = parsed;
    this.step = 1;
  }

  private async connect(): Promise<void> {
    if (this.pairing) return;
    if (this.parsed === null) {
      this.handlePayload(this.link);
      return;
    }
    this.pairing = true;
    this.errorMessage = '';
    const outcome: PairOutcome = await this.store.pairWithLink(this.link);
    this.pairing = false;
    if (!outcome.ok) {
      this.errorMessage = outcome.message;
      if (outcome.limitReached) {
        this.getUIContext().showAlertDialog({
          title: '设备数量已达上限',
          message: outcome.message,
          primaryButton: { value: '稍后再说', action: () => {} },
          secondaryButton: {
            value: '升级 Pro',
            fontColor: $r('app.color.text_primary'),
            action: () => this.getUIContext().getRouter().pushUrl({ url: 'pages/ProStorePage' })
          }
        });
      } else {
        this.toast(outcome.message);
      }
      return;
    }
    this.boundDevice = outcome.device;
    this.step = 2;
  }

  @Builder
  hero() {
    Column({ space: 12 }) {
      Row() {
        Image($r('app.media.ic_terminal'))
          .width(22)
          .height(22)
          .fillColor($r('app.color.action_primary_fg'))
      }
      .width(46)
      .height(46)
      .borderRadius(14)
      .backgroundColor($r('app.color.action_primary_bg'))
      .justifyContent(FlexAlign.Center)

      Text('连接你的电脑')
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text('电脑端运行 DeepSeek Harness，安装「随手派」插件后打开本地控制台。手机扫码或粘贴配对链接，即可在电脑上创建真实的 DSH 会话。')
        .fontSize(13)
        .lineHeight(21)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  scanCard() {
    Column({ space: 12 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 9 }) {
          if (this.scanning) {
            LoadingProgress().width(18).height(18).color($r('app.color.action_primary_fg'))
          } else {
            Image($r('app.media.ic_scan')).width(18).height(18).fillColor($r('app.color.action_primary_fg'))
          }
          Text(this.scanning ? '正在打开相机…' : '扫描电脑端二维码')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.action_primary_fg'))
        }
      }
      .width('100%')
      .height(48)
      .borderRadius(24)
      .backgroundColor($r('app.color.action_primary_bg'))
      .enabled(!this.scanning)
      .onClick(() => this.scan())

      Row({ space: 10 }) {
        Row().height(0.5).layoutWeight(1).backgroundColor($r('app.color.divider'))
        Text('或粘贴配对链接').fontSize(11).fontColor($r('app.color.text_muted'))
        Row().height(0.5).layoutWeight(1).backgroundColor($r('app.color.divider'))
      }
      .width('100%')

      TextArea({ text: this.link, placeholder: 'remoteagent://pair?...' })
        .width('100%')
        .height(84)
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_muted'))
        .backgroundColor($r('app.color.bg_elevated'))
        .borderRadius(12)
        .padding(12)
        .onChange((value: string) => { this.link = value; })

      Row({ space: 10 }) {
        Button('从剪贴板粘贴')
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(19)
          .onClick(() => this.paste())
        Button(this.parsed !== null ? '继续' : '解析链接')
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.action_primary_fg'))
          .backgroundColor($r('app.color.action_primary_bg'))
          .borderRadius(19)
          .enabled(this.link.length > 0 && !this.pairing)
          .onClick(() => this.handlePayload(this.link))
      }
      .width('100%')
    }
    .width('100%')
    .padding(18)
    .borderRadius(20)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  @Builder
  confirmCard() {
    if (this.parsed !== null) {
      Column({ space: 14 }) {
        Row({ space: 10 }) {
          StatusDot({ tone: 'online' })
          Column({ space: 2 }) {
            Text(this.parsed!.deviceName)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text(`${this.parsed!.platform} · 配对码 ${PairingService.sasDisplay(this.parsed!.sas)}`)
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Image($r('app.media.ic_check')).width(16).height(16).fillColor($r('app.color.dot_online'))
        }
        .width('100%')

        Text('配对后手机与电脑之间使用 AES-256-GCM 端到端加密。中继只转发密文，看不到任务、文件或模型输出。')
          .fontSize(12)
          .lineHeight(19)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor($r('app.color.bg_elevated'))

        if (this.errorMessage.length > 0) {
          Text(this.errorMessage)
            .fontSize(11)
            .lineHeight(17)
            .fontColor($r('app.color.dot_danger'))
            .width('100%')
        }

        PrimaryButton({
          label: this.pairing ? '正在配对…' : '确认配对并连接',
          busy: this.pairing,
          isEnabled: !this.pairing,
          onTap: () => this.connect()
        })
      }
      .width('100%')
      .padding(18)
      .borderRadius(20)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
    }
  }

  @Builder
  successCard() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        StatusDot({ tone: 'online' })
        Text(this.store.bridgeState === 'online' && this.store.bridgeHello.pluginVersion.length > 0 ? '连接成功' :
          (this.store.bridgeState === 'online' ? '正在确认电脑…' : '已保存配对'))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
      }
      .width('100%')

      Text(this.boundDevice !== null ? this.boundDevice.deviceName : '电脑')
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text(this.store.bridgeState === 'online' ?
        (this.store.bridgeHello.pluginVersion.length > 0 ? '电脑在线 · 可以开始派活' : '加密通道已建立 · 正在确认 DSH') :
        '已保存凭证，正在建立加密连接…')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')

      Column() {
        ConnectionCheckRow({ label: '设备配对', value: '已完成', tone: 'online' })
        ConnectionCheckRow({
          label: '加密通道',
          value: this.store.bridgeState === 'online' ? '已建立' : '建立中',
          tone: this.store.bridgeState === 'online' ? 'online' : 'warning'
        })
        ConnectionCheckRow({
          label: 'DeepSeek Harness',
          value: this.store.bridgeHello.pluginVersion.length > 0 ? '已就绪' : '确认中',
          tone: this.store.bridgeHello.pluginVersion.length > 0 ? 'online' : 'warning'
        })
        ConnectionCheckRow({
          label: '连接质量',
          value: this.store.bridgeLatency > 0 ? `${this.store.bridgeLatency} ms` : '检测中',
          tone: this.store.bridgeLatency > 0 ? 'online' : 'warning'
        })
      }
      .width('100%')
      .padding({ left: 12, right: 12 })
      .borderRadius(12)
      .backgroundColor($r('app.color.bg_elevated'))

      PrimaryButton({
        label: '进入工作台',
        onTap: () => this.getUIContext().getRouter().back()
      })
    }
    .width('100%')
    .padding(20)
    .borderRadius(20)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
  }

  @Builder
  steps() {
    Row({ space: 6 }) {
      this.stepDot(0, '扫码')
      Row().height(1).layoutWeight(1).backgroundColor($r('app.color.fill_strong'))
      this.stepDot(1, '确认')
      Row().height(1).layoutWeight(1).backgroundColor($r('app.color.fill_strong'))
      this.stepDot(2, '连接')
    }
    .width('100%')
    .padding({ top: 4, bottom: 14 })
  }

  @Builder
  stepDot(index: number, label: string) {
    Column({ space: 5 }) {
      Row()
        .width(7)
        .height(7)
        .borderRadius(4)
        .backgroundColor(index <= this.step ? $r('app.color.text_primary') : $r('app.color.fill_strong'))
      Text(label)
        .fontSize(10)
        .fontColor(index <= this.step ? $r('app.color.text_primary') : $r('app.color.text_muted'))
    }
    .width(52)
  }

  build() {
    Column() {
      DetailHeader({
        title: '连接电脑',
        subtitle: 'DeepSeek Harness · 端到端加密',
        onBack: () => this.getUIContext().getRouter().back()
      })
      Scroll() {
        Column({ space: 14 }) {
          this.steps()
          if (this.step === 0) {
            this.hero()
            this.scanCard()
          } else if (this.step === 1) {
            this.confirmCard()
          } else {
            this.successCard()
          }
          if (this.step === 0) {
            Column({ space: 6 }) {
              Text('电脑端准备')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
              Text('1. 安装并启动 DeepSeek Harness\n2. 安装「随手派 RemoteAgent」插件\n3. 打开插件控制台，显示 6 位配对码\n4. 手机扫码，或复制配对链接粘贴到上方')
                .fontSize(12)
                .lineHeight(21)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
            .padding(16)
            .borderRadius(16)
            .backgroundColor($r('app.color.bg_elevated'))
            .alignItems(HorizontalAlign.Start)
          }
          Row().height(20)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 6 })
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_canvas'))
  }
}
