import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppConstants } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import { Layout } from '../common/Layout';
import { DevicePlatform, PairedDevice } from '../common/Types';
import { AppStore, PairOutcome } from '../services/AppStore';
import { ParsedPairing, PairingService } from '../services/PairingService';
import { PrimaryButton, StatusDot } from '../components/CommonUi';
import { DetailHeader } from '../components/NavHeader';

/** P04 扫码配对：扫描 → 双端安全码核对 → 互签设备证书。 */
@Entry
@ComponentV2
struct PairingPage {
  @Local store: AppStore = AppStore.getInstance();
  @Local step: number = 0;
  @Local parsed: ParsedPairing | null = null;
  @Local boundDevice: PairedDevice | null = null;
  @Local scanOffset: number = 10;
  @Local scanning: boolean = false;
  private scanTimer: number = -1;

  aboutToAppear(): void {
    this.scanTimer = setInterval(() => {
      if (this.step === 0) {
        this.scanOffset = this.scanOffset > 20 ? 10 : 150;
      }
    }, 1200);
  }

  aboutToDisappear(): void {
    if (this.scanTimer >= 0) {
      clearInterval(this.scanTimer);
      this.scanTimer = -1;
    }
  }

  onBackPress(): boolean {
    this.getUIContext().getRouter().back();
    return true;
  }

  private defaultDirsText(platform: DevicePlatform): string {
    const dirs = PairingService.defaultDirs(platform);
    let text = '';
    for (let i = 0; i < dirs.length; i++) {
      if (i > 0) text += ' / ';
      text += dirs[i].path;
    }
    return text;
  }

  private deviceDirsText(device: PairedDevice): string {
    let text = '';
    for (let i = 0; i < device.sandboxDirs.length; i++) {
      if (i > 0) text += ' / ';
      text += device.sandboxDirs[i].path;
    }
    return text.length > 0 ? text : '未授权';
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2200 });
    } catch (_e) {
      // best-effort
    }
  }

  private async startScan(): Promise<void> {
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
        this.handlePayload(result.originalValue);
      }
    } catch (e) {
      this.scanning = false;
      const err = e as BusinessError;
      if (err.code !== undefined && err.code !== 0) {
        this.toast('扫码未完成，可使用演示配对码继续');
      }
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

  private useDemoPayload(): void {
    this.handlePayload(PairingService.demoPayload());
  }

  private bind(): void {
    if (this.parsed === null) return;
    const outcome: PairOutcome = this.store.pairDevice(this.parsed);
    if (!outcome.ok) {
      if (outcome.limitReached) {
        this.getUIContext().showAlertDialog({
          title: '设备数量已达上限',
          message: outcome.message,
          primaryButton: {
            value: '稍后再说',
            action: () => {
            }
          },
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
  stepIndicator(index: number, label: string) {
    Column({ space: 5 }) {
      Row() {
        if (index < this.step) {
          Image($r('app.media.ic_check'))
            .width(12)
            .height(12)
            .fillColor($r('app.color.action_primary_fg'))
        } else {
          Text(`${index + 1}`)
            .fontSize(10)
            .fontColor(index === this.step ? $r('app.color.action_primary_fg') : $r('app.color.text_muted'))
        }
      }
      .width(22)
      .height(22)
      .borderRadius(11)
      .backgroundColor(index <= this.step ? $r('app.color.action_primary_bg') : $r('app.color.fill_subtle'))
      .justifyContent(FlexAlign.Center)

      Text(label)
        .fontSize(10)
        .fontColor(index === this.step ? $r('app.color.text_primary') : $r('app.color.text_muted'))
    }
    .layoutWeight(1)
  }

  @Builder
  stepHeader() {
    Row({ space: 4 }) {
      this.stepIndicator(0, '扫码')
      Row()
        .height(1)
        .layoutWeight(0.4)
        .backgroundColor($r('app.color.fill_strong'))
      this.stepIndicator(1, '核对安全码')
      Row()
        .height(1)
        .layoutWeight(0.4)
        .backgroundColor($r('app.color.fill_strong'))
      this.stepIndicator(2, '完成')
    }
    .width('100%')
    .padding({ top: 4, bottom: 8 })
  }

  @Builder
  scanBox() {
    Stack({ alignContent: Alignment.Top }) {
      Column({ space: 10 }) {
        Image($r('app.media.ic_scan'))
          .width(46)
          .height(46)
          .fillColor($r('app.color.text_muted'))
        Text('将电脑端 remoteagentd 的配对二维码放入取景框')
          .fontSize(12)
          .fontColor($r('app.color.text_muted'))
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })
      }
      .width('100%')
      .height(220)
      .justifyContent(FlexAlign.Center)

      Row()
        .width('86%')
        .height(1.5)
        .backgroundColor($r('app.color.text_primary'))
        .opacity(0.5)
        .translate({ y: this.scanOffset })
        .animation({ duration: 1100, curve: Curve.EaseInOut })
    }
    .width('100%')
    .height(220)
    .borderRadius(18)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 1, color: $r('app.color.border_subtle') })
    .clip(true)
  }

  @Builder
  scanStep() {
    Column({ space: 16 }) {
      Row({ space: 8 }) {
        Text('扫码配对')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        StatusDot({ tone: 'online' })
        Blank()
        Text('120s 有效')
          .fontSize(11)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')

      this.scanBox()

      Column({ space: 10 }) {
        InfoLine({ label: '密钥协商', value: AppConstants.E2EE_KEX })
        InfoLine({ label: '身份签名', value: AppConstants.E2EE_SIGN_ALG })
        InfoLine({ label: '会话加密', value: AppConstants.E2EE_CIPHER })
        InfoLine({ label: '证书存储', value: '鸿蒙 Asset Store / HUKS', last: true })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      .borderRadius(16)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })

      PrimaryButton({
        label: this.scanning ? '正在调起系统扫码…' : '扫描电脑端二维码',
        busy: this.scanning,
        onTap: () => this.startScan()
      })

      Button('使用演示配对码继续')
        .width('100%')
        .height(40)
        .fontSize(13)
        .fontColor($r('app.color.text_primary'))
        .backgroundColor($r('app.color.fill_subtle'))
        .borderRadius(20)
        .onClick(() => this.useDemoPayload())

      Row({ space: 6 }) {
        Image($r('app.media.ic_info'))
          .width(13)
          .height(13)
          .fillColor($r('app.color.text_muted'))
        Text('未部署电脑端时，演示配对码只走通手机端流程，不会连接真实电脑')
          .fontSize(10)
          .lineHeight(15)
          .fontColor($r('app.color.text_muted'))
          .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
  }

  @Builder
  verifyStep() {
    if (this.parsed !== null) {
      Column({ space: 16 }) {
        Text('核对双端安全码')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
          .width('100%')

        Column({ space: 6 }) {
          Text(this.parsed!.deviceName)
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text(this.parsed!.platform === 'harmony_pc' ? 'HarmonyOS PC' :
            (this.parsed!.platform === 'windows' ? 'Windows' : 'macOS'))
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
          Text(PairingService.sasDisplay(this.parsed!.sas))
            .fontSize(38)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .letterSpacing(2)
            .margin({ top: 10, bottom: 4 })
          Text('请确认电脑端显示的安全码与之完全一致')
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .padding(20)
        .borderRadius(18)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .alignItems(HorizontalAlign.Center)

        Column({ space: 10 }) {
          InfoLine({ label: '设备指纹', value: Formatters.shortHash(this.parsed!.publicKeyFingerprint), mono: true })
          InfoLine({ label: '局域网直连', value: this.parsed!.lanHint ? this.parsed!.lanHint : '未通告（走加密中继）', mono: true })
          InfoLine({ label: '沙箱目录', value: this.defaultDirsText(this.parsed!.platform) })
          InfoLine({ label: '双端确认', value: '6 位安全码目视一致', last: true })
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
        .borderRadius(16)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })

        PrimaryButton({ label: '核对一致并绑定', onTap: () => this.bind() })

        Button('重新扫码')
          .width('100%')
          .height(40)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(20)
          .onClick(() => {
            this.parsed = null;
            this.step = 0;
          })

        Row({ space: 6 }) {
          Image($r('app.media.ic_shield'))
            .width(13)
            .height(13)
            .fillColor($r('app.color.text_muted'))
          Text('绑定后双方互签 Ed25519 设备证书，任一端可随时单方面吊销')
            .fontSize(10)
            .lineHeight(15)
            .fontColor($r('app.color.text_muted'))
            .layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  successStep() {
    if (this.boundDevice !== null) {
      Column({ space: 16 }) {
        Column({ space: 10 }) {
          Column() {
            Image($r('app.media.ic_check'))
              .width(30)
              .height(30)
              .fillColor($r('app.color.action_primary_fg'))
          }
          .width(64)
          .height(64)
          .borderRadius(32)
          .backgroundColor($r('app.color.action_primary_bg'))
          .justifyContent(FlexAlign.Center)

          Text('已完成加密配对')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(this.boundDevice!.deviceName)
            .fontSize(13)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .padding(24)
        .borderRadius(18)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .alignItems(HorizontalAlign.Center)

        Column({ space: 10 }) {
          InfoLine({ label: '连接模式', value: this.boundDevice!.modeLabel() })
          InfoLine({ label: '设备证书', value: Formatters.shortHash(this.boundDevice!.certificateSerial), mono: true })
          InfoLine({ label: '公钥指纹', value: Formatters.fingerprint(this.boundDevice!.publicKeyFingerprint), mono: true })
          InfoLine({ label: '授权目录', value: this.deviceDirsText(this.boundDevice!), last: true })
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
        .borderRadius(16)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })

        PrimaryButton({
          label: '开始派活',
          onTap: () => this.getUIContext().getRouter().back()
        })

        Button('再配一台')
          .width('100%')
          .height(40)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(20)
          .onClick(() => {
            this.boundDevice = null;
            this.parsed = null;
            this.step = 0;
          })
      }
      .width('100%')
    }
  }

  build() {
    Column() {
      DetailHeader({
        title: '扫码配对',
        subtitle: '端到端加密 · 无需填写 IP 与密码',
        onBack: () => this.getUIContext().getRouter().back()
      })

      Scroll() {
        Column({ space: 16 }) {
          this.stepHeader()
          if (this.step === 0) {
            this.scanStep()
          } else if (this.step === 1) {
            this.verifyStep()
          } else {
            this.successStep()
          }
          Row().height(24)
        }
        .width('100%')
        .constraintSize({ maxWidth: 560 })
        .padding({ left: Layout.gutter(this.store.currentBreakpoint), right: Layout.gutter(this.store.currentBreakpoint), top: 4 })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: 560 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('app.color.bg_canvas'))
  }
}

@ComponentV2
struct InfoLine {
  @Param label: string = '';
  @Param value: string = '';
  @Param mono: boolean = false;
  @Param last: boolean = false;

  build() {
    Column() {
      Row({ space: 12 }) {
        Text(this.label)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        Blank()
        Text(this.value)
          .fontSize(12)
          .fontFamily(this.mono ? 'monospace' : 'HarmonyOS Sans')
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.End)
          .maxLines(2)
      }
      .width('100%')
      .padding({ top: 10, bottom: 10 })

      if (!this.last) {
        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor($r('app.color.divider'))
      }
    }
    .width('100%')
  }
}
