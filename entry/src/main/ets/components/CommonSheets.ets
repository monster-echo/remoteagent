import { promptAction } from '@kit.ArkUI';
import { AppConstants } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import { McpTool, PairedDevice } from '../common/Types';
import { Chevron, PrimaryButton, StatusDot } from './CommonUi';
import { BrandMark } from './BrandMark';

@ComponentV2
export struct SheetTitle {
  @Param title: string = '';
  @Param subtitle: string = '';

  build() {
    Column({ space: 3 }) {
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
      if (this.subtitle) {
        Text(this.subtitle)
          .fontSize(12)
          .lineHeight(18)
          .fontColor($r('app.color.text_secondary'))
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct InfoRow {
  @Param label: string = '';
  @Param value: string = '';
  @Param mono: boolean = false;
  @Param last: boolean = false;

  build() {
    Column() {
      Row({ space: 12 }) {
        Text(this.label)
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
        Blank()
        Text(this.value)
          .fontSize(13)
          .fontFamily(this.mono ? 'monospace' : 'HarmonyOS Sans')
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.End)
          .maxLines(2)
      }
      .width('100%')
      .padding({ top: 11, bottom: 11 })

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

/** 受控设备切换：显示连接模式与 RTT，底部直达扫码配对。 */
@ComponentV2
export struct DeviceSheet {
  @Param devices: PairedDevice[] = [];
  @Param currentId: string = '';
  @Param onSelect: (deviceId: string) => void = (_deviceId: string) => {};
  @Param onPair: () => void = () => {};
  @Param onManage: () => void = () => {};

  build() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Text('受控设备')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('局域网优先直连，外出自动回落 E2EE 中继')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Button('设备')
          .height(30)
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(15)
          .padding({ left: 12, right: 12 })
          .onClick(() => this.onManage())
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Column() {
        ForEach(this.devices, (device: PairedDevice, index: number) => {
          Column() {
            Row({ space: 10 }) {
              StatusDot({ tone: device.isOnline() ? 'online' : 'muted' })
              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(device.deviceName)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.text_primary'))
                  if (device.isDemo) {
                    Text('演示')
                      .fontSize(9)
                      .fontColor($r('app.color.text_muted'))
                      .backgroundColor($r('app.color.fill_subtle'))
                      .borderRadius(5)
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  }
                }
                Text(`${device.platformLabel()} · ${device.modeLabel()} · ${Formatters.rtt(device.rttMs)}`)
                  .fontSize(11)
                  .fontColor($r('app.color.text_secondary'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (device.deviceId === this.currentId) {
                Image($r('app.media.ic_check'))
                  .width(16)
                  .height(16)
                  .fillColor($r('app.color.text_primary'))
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .onClick(() => this.onSelect(device.deviceId))

            if (index < this.devices.length - 1) {
              Row()
                .width('100%')
                .height(0.5)
                .backgroundColor($r('app.color.divider'))
                .margin({ left: 14 })
            }
          }
          .width('100%')
        }, (device: PairedDevice) => device.deviceId)

        if (this.devices.length === 0) {
          Column({ space: 4 }) {
            Text('还没有配对电脑')
              .fontSize(14)
              .fontColor($r('app.color.text_primary'))
            Text('在电脑端安装 DeepSeek Harness 并启用随手派插件，扫描配对二维码')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')
          .padding(20)
        }
      }
      .width('100%')
      .borderRadius(16)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .clip(true)

      PrimaryButton({ label: '扫码配对', onTap: () => this.onPair() })

      Row({ space: 8 }) {
        Image($r('app.media.ic_lock'))
          .width(14)
          .height(14)
          .fillColor($r('app.color.text_muted'))
        Text('配对使用一次性二维码 + 32 字节配对密钥；密钥仅存手机 HUKS 与电脑端 DSH 凭证')
          .fontSize(11)
          .lineHeight(16)
          .fontColor($r('app.color.text_muted'))
          .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

/** 已配对电脑管理：展示令牌指纹、配对时间与移除。 */
@ComponentV2
export struct CertificatesSheet {
  @Param devices: PairedDevice[] = [];
  @Param onRevoke: (deviceId: string) => void = (_deviceId: string) => {};

  private confirmRevoke(device: PairedDevice): void {
    this.getUIContext().showAlertDialog({
      title: '移除已配对电脑？',
      message: `将立即撤销「${device.deviceName}」的信任关系，之后需要重新扫码配对才能派活。`,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '吊销',
        fontColor: $r('app.color.dot_danger'),
        action: () => this.onRevoke(device.deviceId)
      }
    });
  }

  build() {
    Column({ space: 14 }) {
      SheetTitle({
        title: '已配对电脑',
        subtitle: '设备令牌 SHA-256 指纹；移除为单方面即时生效'
      })

      ForEach(this.devices, (device: PairedDevice) => {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            StatusDot({ tone: device.isOnline() ? 'online' : 'muted' })
            Text(device.deviceName)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Blank()
            Text(device.platformLabel())
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
          .width('100%')

          Text(Formatters.fingerprint(device.publicKeyFingerprint))
            .fontSize(11)
            .fontFamily('monospace')
            .lineHeight(17)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')

          Row({ space: 8 }) {
            Text(`签发于 ${Formatters.dateTime(device.pairedAt)}`)
              .fontSize(10)
              .fontColor($r('app.color.text_muted'))
            Blank()
            Button('吊销')
              .height(30)
              .fontSize(11)
              .fontColor($r('app.color.dot_danger'))
              .backgroundColor($r('app.color.danger_soft'))
              .borderRadius(13)
              .padding({ left: 10, right: 10 })
              .onClick(() => this.confirmRevoke(device))
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .borderRadius(14)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
        .alignItems(HorizontalAlign.Start)
      }, (device: PairedDevice) => device.deviceId)

      if (this.devices.length === 0) {
        Column({ space: 4 }) {
          Text('暂无已配对电脑')
            .fontSize(14)
            .fontColor($r('app.color.text_primary'))
          Text('扫码配对后会自动签发')
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }
        .width('100%')
        .padding(20)
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

@ComponentV2
export struct E2eeSheet {
  build() {
    Column({ space: 14 }) {
      SheetTitle({ title: '端到端加密', subtitle: '云中继只转发密文帧，服务端零明文' })

      Column() {
        InfoRow({ label: '会话加密', value: AppConstants.E2EE_CIPHER, mono: true })
        InfoRow({ label: '传输加密', value: AppConstants.E2EE_SIGN_ALG, mono: true })
        InfoRow({ label: '密钥来源', value: AppConstants.E2EE_KEX, mono: true })
        InfoRow({ label: '审批凭证', value: '一次性签名 · 3 分钟 TTL', mono: false })
        InfoRow({ label: '中继可见数据', value: '仅路由元数据与密文长度', mono: false })
        InfoRow({ label: '密钥存储', value: 'HUKS 硬件安全区 · 不可导出', mono: false, last: true })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      .borderRadius(14)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

@ComponentV2
export struct PermissionsSheet {
  build() {
    Column({ space: 14 }) {
      SheetTitle({ title: '系统权限', subtitle: '全部按最小必要、仅在使用时调用' })

      Column() {
        InfoRow({ label: '麦克风', value: '仅语音派活时 · 端侧转写后销毁' })
        InfoRow({ label: '相机', value: '仅扫码配对时 · 系统安全扫码器' })
        InfoRow({ label: '生物识别', value: '仅高危审批时 · UserAuth Kit' })
        InfoRow({ label: '网络访问', value: '局域网直连 / E2EE 中继' })
        InfoRow({ label: '通知与实况窗', value: '任务进度与待审批提醒' })
        InfoRow({ label: '文件访问', value: '仅你授权的电脑目录沙箱', last: true })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      .borderRadius(14)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })

      Text('撤回方式：系统设置 > 应用 > 随手派 > 权限，或在本页随时关闭实况窗与生物验证。')
        .fontSize(11)
        .lineHeight(17)
        .fontColor($r('app.color.text_muted'))
        .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

/** 小艺意图演示入口：真实 Intents Kit 接入后由系统意图直接唤起。 */
@ComponentV2
export struct XiaoyiSheet {
  @Param onDispatch: (templateId: string) => void = (_templateId: string) => {};

  private suggestions(): string[] {
    return [
      '小艺，用随手派让 Mac Studio 整理下载文件夹',
      '小艺，让家里电脑汇总今天的未读邮件',
      '小艺，在广州电脑上跑一遍构建巡检'
    ];
  }

  private templates(): string[] {
    return ['clean', 'mail', 'build'];
  }

  build() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Column() {
          Image($r('app.media.ic_spark'))
            .width(20)
            .height(20)
            .fillColor($r('app.color.action_primary_fg'))
        }
        .width(38)
        .height(38)
        .borderRadius(12)
        .backgroundColor($r('app.color.action_primary_bg'))
        .justifyContent(FlexAlign.Center)

        Column({ space: 3 }) {
          Text('小艺意图直达')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text('身在外，说出目标即可派活；待系统意图上线后免开 App')
            .fontSize(12)
            .lineHeight(18)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Column() {
        ForEach(this.suggestions(), (text: string, index: number) => {
          Column() {
            Row({ space: 8 }) {
              Text(`“${text}”`)
                .fontSize(13)
                .fontColor($r('app.color.text_primary'))
                .maxLines(2)
                .layoutWeight(1)
              Text('派发')
                .fontSize(11)
                .fontColor($r('app.color.text_secondary'))
              Chevron()
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .onClick(() => this.onDispatch(this.templates()[index]))

            if (index < this.suggestions().length - 1) {
              Row()
                .width('100%')
                .height(0.5)
                .backgroundColor($r('app.color.divider'))
                .margin({ left: 14 })
            }
          }
          .width('100%')
        }, (text: string, index: number) => `${index}`)
      }
      .width('100%')
      .borderRadius(14)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .clip(true)

      Row({ space: 8 }) {
        Image($r('app.media.ic_info'))
          .width(14)
          .height(14)
          .fillColor($r('app.color.text_muted'))
        Text('当前版本内置演示入口；正式接入 Intents Kit 后将出现在小艺对话、建议与搜索。')
          .fontSize(11)
          .lineHeight(16)
          .fontColor($r('app.color.text_muted'))
          .layoutWeight(1)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

@ComponentV2
export struct McpDetailSheet {
  @Param tool: McpTool | null = null;
  @Param onToggle: (enabled: boolean) => void = (_enabled: boolean) => {};

  build() {
    Column({ space: 14 }) {
      if (this.tool !== null) {
        Row({ space: 10 }) {
          Column() {
            Image($r('app.media.ic_terminal'))
              .width(20)
              .height(20)
              .fillColor($r('app.color.action_primary_fg'))
          }
          .width(38)
          .height(38)
          .borderRadius(12)
          .backgroundColor($r('app.color.action_primary_bg'))
          .justifyContent(FlexAlign.Center)

          Column({ space: 3 }) {
            Text(this.tool.name)
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text(this.tool.detail)
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)

        Column() {
          InfoRow({ label: '权限等级', value: this.tool.permission })
          InfoRow({ label: '风险说明', value: this.tool.riskNote })
          InfoRow({ label: '来源', value: this.tool.builtin ? '内置工具' : '外部 MCP Server' })
          InfoRow({ label: '运行端', value: 'DeepSeek Harness · 随手派插件', last: true })
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
        .borderRadius(14)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })

        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text('允许手机端启用')
              .fontSize(14)
              .fontColor($r('app.color.text_primary'))
            Text('停用后电脑端会立即拒绝该工具的调用')
              .fontSize(11)
              .fontColor($r('app.color.text_secondary'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.tool.enabled })
            .selectedColor($r('app.color.action_primary_bg'))
            .onChange((value: boolean) => this.onToggle(value))
        }
        .width('100%')
        .padding(14)
        .borderRadius(14)
        .backgroundColor($r('app.color.bg_surface'))
        .border({ width: 0.5, color: $r('app.color.border_subtle') })
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}

@ComponentV2
export struct FeedbackSheet {
  @Param onSubmit: (text: string) => void = (_text: string) => {};
  @Local text: string = '';

  private submit(): void {
    const value = this.text.trim();
    if (value.length === 0) {
      try {
        promptAction.showToast({ message: '请先填写问题或建议', duration: 1600 });
      } catch (_e) {
        // best-effort
      }
      return;
    }
    this.onSubmit(value);
    this.text = '';
  }

  build() {
    Column({ space: 14 }) {
      SheetTitle({ title: '意见反馈', subtitle: `也可以直接发邮件到 ${AppConstants.SUPPORT_EMAIL}` })

      TextArea({ text: this.text, placeholder: '请描述遇到的问题、复现步骤或希望新增的能力…' })
        .width('100%')
        .height(140)
        .fontSize(14)
        .fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_muted'))
        .backgroundColor($r('app.color.bg_elevated'))
        .borderRadius(12)
        .padding(12)
        .onChange((value: string) => {
          this.text = value;
        })

      PrimaryButton({ label: '提交反馈', onTap: () => this.submit() })

      Row({ space: 6 }) {
        BrandMark({ markSize: 18 })
        Text('反馈不包含任务指令正文、文件内容与截图')
          .fontSize(10)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}
