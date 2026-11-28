import { common } from '@kit.AbilityKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { promptAction } from '@kit.ArkUI';
import { Formatters } from '../common/Formatters';
import { TaskArtifact } from '../common/Types';
import { GhostButton, PrimaryButton, StatusDot } from './CommonUi';
import { SheetTitle } from './CommonSheets';

/** 产物预览：文本类直接看正文，截图类展示 E2EE 回传的单帧图像。 */
@ComponentV2
export struct ArtifactSheet {
  @Param artifact: TaskArtifact | null = null;
  @Param onClose: () => void = () => {};
  @Local imageFailed: boolean = false;

  aboutToAppear(): void {
    this.imageFailed = false;
  }

  private fileName(): string {
    return this.artifact !== null ? this.artifact.fileName : '';
  }

  private meta(): string {
    if (this.artifact === null) return '';
    return `${this.artifact.mimeType} · ${Formatters.bytes(this.artifact.sizeBytes)} · ${Formatters.dateTime(this.artifact.createdAt)}`;
  }

  private isShot(): boolean {
    return this.artifact !== null && this.artifact.isScreenshot;
  }

  private artifactPath(): string {
    return this.artifact !== null ? this.artifact.localPath : '';
  }

  private artifactContent(): string {
    return this.artifact !== null ? this.artifact.content : '';
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (_e) {
      // best-effort
    }
  }

  private async saveToFiles(): Promise<void> {
    const artifact = this.artifact;
    if (artifact === null) return;
    if (!artifact.localPath) {
      this.toast('产物文件尚未落盘，请稍后重试');
      return;
    }
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const docPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [artifact.fileName];
      const uris = await docPicker.save(options);
      if (!uris || uris.length === 0) return;
      const src = fs.openSync(artifact.localPath, fs.OpenMode.READ_ONLY);
      const dest = fs.openSync(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      const stat = fs.statSync(src.fd);
      const buffer = new ArrayBuffer(stat.size);
      fs.readSync(src.fd, buffer);
      fs.writeSync(dest.fd, buffer);
      fs.closeSync(src);
      fs.closeSync(dest);
      this.toast('已保存至本地文件');
    } catch (e) {
      this.toast('保存失败，请检查文件权限');
    }
  }

  private async shareArtifact(): Promise<void> {
    const artifact = this.artifact;
    if (artifact === null) return;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (artifact.isScreenshot && artifact.localPath) {
        const data = new systemShare.SharedData({
          utd: 'general.png',
          uri: fileUri.getUriFromPath(artifact.localPath),
          title: artifact.fileName
        });
        data.addRecord({
          utd: 'general.plain-text',
          content: `随手派 · ${artifact.fileName}`
        });
        await new systemShare.ShareController(data).show(context, {});
      } else {
        const data = new systemShare.SharedData({
          utd: 'general.plain-text',
          content: artifact.content
        });
        await new systemShare.ShareController(data).show(context, {});
      }
    } catch (_e) {
      this.toast('当前设备不支持系统分享');
    }
  }

  @Builder
  desktopMock() {
    Column({ space: 0 }) {
      Row({ space: 6 }) {
        Row().width(8).height(8).borderRadius(4).backgroundColor($r('app.color.dot_danger'))
        Row().width(8).height(8).borderRadius(4).backgroundColor($r('app.color.dot_warning'))
        Row().width(8).height(8).borderRadius(4).backgroundColor($r('app.color.dot_online'))
        Blank()
        Text('remoteagentd · 单帧快照')
          .fontSize(9)
          .fontColor($r('app.color.text_muted'))
      }
      .width('100%')
      .height(30)
      .padding({ left: 10, right: 10 })
      .backgroundColor($r('app.color.bg_elevated'))

      Row({ space: 10 }) {
        Column({ space: 6 }) {
          Text('下载')
            .fontSize(10)
            .fontColor($r('app.color.text_primary'))
          ForEach(['Docs', 'Media', 'Archives'], (name: string) => {
            Text(name)
              .fontSize(10)
              .fontColor($r('app.color.text_secondary'))
          }, (name: string) => name)
        }
        .width(74)
        .height('100%')
        .padding({ top: 12, left: 10 })
        .backgroundColor($r('app.color.bg_surface'))
        .alignItems(HorizontalAlign.Start)

        Column({ space: 8 }) {
          ForEach(['Xcode_16_beta.dmg', 'node-v20.11.pkg', 'Q4合作报价单.pdf', '架构评审纪要.md'], (name: string) => {
            Row({ space: 6 }) {
              Image($r('app.media.ic_file'))
                .width(11)
                .height(11)
                .fillColor($r('app.color.text_muted'))
              Text(name)
                .fontSize(9)
                .fontColor($r('app.color.text_secondary'))
            }
            .width('100%')
          }, (name: string) => name)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 12 })
        .height('100%')
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height(190)
    .borderRadius(12)
    .backgroundColor($r('app.color.bg_elevated'))
    .clip(true)
  }

  build() {
    Column({ space: 14 }) {
      if (this.artifact !== null) {
        SheetTitle({ title: this.fileName(), subtitle: this.meta() })

        if (this.isShot()) {
          if (this.artifactPath() && !this.imageFailed) {
            Image(`file://${this.artifactPath()}`)
              .width('100%')
              .height(190)
              .objectFit(ImageFit.Cover)
              .borderRadius(12)
              .backgroundColor($r('app.color.bg_elevated'))
              .onError(() => {
                this.imageFailed = true;
              })
          } else {
            this.desktopMock()
          }
          Row({ space: 6 }) {
            StatusDot({ tone: 'online' })
            Text('单帧截图经 AES-256-GCM 加密回传，不做持续桌面串流')
              .fontSize(11)
              .fontColor($r('app.color.text_muted'))
          }
          .width('100%')
        } else {
          Scroll() {
            Text(this.artifactContent())
              .fontSize(12)
              .fontFamily('monospace')
              .lineHeight(19)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
          }
      .align(Alignment.Top)
          .width('100%')
          .height(260)
          .scrollBar(BarState.Off)
          .padding(14)
          .borderRadius(12)
          .backgroundColor($r('app.color.bg_elevated'))
          .border({ width: 0.5, color: $r('app.color.border_subtle') })
        }

        Row({ space: 10 }) {
          GhostButton({ label: '关闭', onTap: () => this.onClose() })
          Row() {
            PrimaryButton({ label: '保存至文件', onTap: () => this.saveToFiles() })
          }
          .layoutWeight(1.4)
        }
        .width('100%')

        Button('通过系统面板分享')
          .width('100%')
          .height(38)
          .fontSize(13)
          .fontColor($r('app.color.text_primary'))
          .backgroundColor($r('app.color.fill_subtle'))
          .borderRadius(19)
          .onClick(() => this.shareArtifact())
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 6, bottom: 26 })
  }
}
