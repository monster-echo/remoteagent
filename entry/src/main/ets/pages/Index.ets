import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { Formatters } from '../common/Formatters';
import { Layout } from '../common/Layout';
import {
  DispatchResult,
  LegalDocParams,
  McpTool,
  TaskArtifact,
  TaskDetailParams
} from '../common/Types';
import { AppStore } from '../services/AppStore';
import { VoiceInputService } from '../services/VoiceInputService';
import { BrandMark } from '../components/BrandMark';
import { Chevron, StatusDot } from '../components/CommonUi';
import { PrivacyConsentDialog } from '../components/PrivacyConsentDialog';
import { ConfirmDialog } from '../components/ConfirmDialog';
import { ArtifactSheet } from '../components/ArtifactSheet';
import {
  CertificatesSheet,
  DeviceSheet,
  E2eeSheet,
  FeedbackSheet,
  McpDetailSheet,
  PermissionsSheet,
  XiaoyiSheet
} from '../components/CommonSheets';
import { ApprovalSheet, PlanSheet } from '../components/PlanApprovalSheets';
import { DispatchView } from '../views/DispatchView';
import { CapabilitiesView } from '../views/CapabilitiesView';
import { SettingsView } from '../views/SettingsView';

/**
 * 主框架：
 * - 手机/折叠屏：3 Tab（派活 / 能力 / 设置）+ 134×5vp 小艺指示条；
 * - 平板/鸿蒙 PC：左侧栏导航，右侧最大化工作区；
 * - 所有 bindSheet / 弹窗 / 路由集中在这一层，页面只关心自己的内容。
 */
@Entry
@ComponentV2
struct Index {
  @Local store: AppStore = AppStore.getInstance();
  @Local activeTab: number = 0;
  @Local sidebarCollapsed: boolean = false;
  @Local hoverNav: number = -1;
  @Local showSheet: string = '';
  @Local selectedMcpId: string = '';
  @Local artifact: TaskArtifact | null = null;
  @Local showPrivacyPreview: boolean = false;
  @Local showWipeConfirm: boolean = false;

  aboutToAppear(): void {
    this.store.registerApprovalListener(() => {
      this.showSheet = 'approval';
    });
    this.store.registerDispatchListener((templateId: string) => {
      setTimeout(() => this.dispatchTemplate(templateId), 60);
    });
    this.store.registerRouteListener((taskId: string) => {
      this.activeTab = 0;
      setTimeout(() => this.openTask(taskId), 60);
    });
  }

  aboutToDisappear(): void {
    this.store.clearApprovalListener();
    this.store.clearDispatchListener();
    this.store.clearRouteListener();
  }

  onPageShow(): void {
    this.store.checkApprovalExpiry();
    if (this.store.task !== null && this.store.task.status === 'awaiting_risk_approval') {
      this.showSheet = 'approval';
    }
  }

  onBackPress(): boolean {
    if (this.showSheet !== '') {
      this.showSheet = '';
      return true;
    }
    if (this.activeTab !== 0) {
      this.activeTab = 0;
      return true;
    }
    return false;
  }

  private toast(message: string): void {
    try {
      promptAction.showToast({ message: message, duration: 2000 });
    } catch (_e) {
      // best-effort
    }
  }

  private push(url: string, params?: Object): void {
    this.getUIContext().getRouter().pushUrl({ url: url, params: params }).catch((e: Error) => {
      this.toast(`打开页面失败：${e.message}`);
    });
  }

  private openTask(taskId: string): void {
    const detail: TaskDetailParams = { taskId: taskId, focusApproval: false };
    this.push('pages/TaskDetailPage', detail);
  }

  private openLegal(docType: string): void {
    const params: LegalDocParams = { docType: docType };
    this.push('pages/LegalDocPage', params);
  }

  private openPairing(): void {
    this.showSheet = '';
    this.push('pages/PairingPage');
  }

  private openPro(): void {
    this.push('pages/ProStorePage');
  }

  private openModel(): void {
    this.push('pages/ModelConfigPage');
  }

  private openAudit(): void {
    this.push('pages/AuditLogPage');
  }

  private openHistory(): void {
    this.push('pages/TaskHistoryPage');
  }

  private handleDispatchResult(result: DispatchResult): void {
    if (!result.ok) {
      if (result.quotaExceeded) {
        this.promptUpgrade(result.message);
      } else {
        this.toast(result.message);
        if (result.message.includes('离线') || result.message.includes('配对')) {
          this.showSheet = 'devices';
        }
      }
      return;
    }
    this.activeTab = 0;
    if (result.task !== null && result.task.status === 'awaiting_plan_confirm') {
      this.showSheet = 'plan';
    } else {
      this.toast('已开始执行');
    }
  }

  private promptUpgrade(message: string): void {
    this.getUIContext().showAlertDialog({
      title: '今日免费额度已用完',
      message: message,
      primaryButton: {
        value: '稍后再说',
        action: () => {
        }
      },
      secondaryButton: {
        value: '升级 Pro',
        fontColor: $r('app.color.text_primary'),
        action: () => this.openPro()
      }
    });
  }

  private dispatchTemplate(templateId: string): void {
    if (this.store.devices.length === 0) {
      this.toast('请先扫码配对一台电脑');
      this.showSheet = 'devices';
      return;
    }
    if (this.store.task !== null && this.store.task.status === 'awaiting_risk_approval') {
      this.showSheet = 'approval';
      this.toast('请先处理当前高危审批');
      return;
    }
    const result = this.store.dispatchTemplate(templateId);
    this.handleDispatchResult(result);
  }

  private dispatchPrompt(prompt: string): void {
    if (prompt.trim().length === 0) {
      this.toast('请输入要交给电脑的任务');
      return;
    }
    if (this.store.devices.length === 0) {
      this.toast('请先扫码配对一台电脑');
      this.showSheet = 'devices';
      return;
    }
    if (this.store.task !== null && this.store.task.status === 'awaiting_risk_approval') {
      this.showSheet = 'approval';
      this.toast('请先处理当前高危审批');
      return;
    }
    const result = this.store.dispatchPrompt(prompt);
    this.handleDispatchResult(result);
  }

  private confirmPlan(taskId: string): void {
    const ok = this.store.confirmPlan(taskId);
    this.showSheet = '';
    if (ok) {
      this.activeTab = 0;
      this.toast('计划已批准，电脑端开始执行');
    } else {
      this.toast('计划已失效，请重新派活');
    }
  }

  private cancelPlan(): void {
    this.store.cancelPlan();
    this.showSheet = '';
    this.toast('已取消本次计划');
  }

  private abortTask(): void {
    const ok = this.store.abortTask();
    this.showSheet = '';
    this.toast(ok ? '已触发急停，子进程已终止' : '当前没有进行中的任务');
  }

  private takeSnapshot(): void {
    const artifact = this.store.requestSnapshot();
    if (artifact === null) {
      this.toast('任务未在运行，无法请求快照');
      return;
    }
    this.artifact = artifact;
    this.showSheet = 'artifact';
  }

  private openArtifact(artifact: TaskArtifact): void {
    this.artifact = artifact;
    this.showSheet = 'artifact';
  }

  private async exportBackup(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const cipher = await this.store.buildBackup();
      const docPicker = new picker.DocumentViewPicker(context);
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [this.store.backupFileName()];
      const uris = await docPicker.save(options);
      if (!uris || uris.length === 0) return;
      const file = fs.openSync(uris[0], fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, cipher);
      fs.closeSync(file);
      this.toast('已导出 HUKS 加密备份');
    } catch (_e) {
      this.toast('导出失败，请稍后重试');
    }
  }

  private async wipeAll(): Promise<void> {
    this.showWipeConfirm = false;
    await this.store.wipeAll();
    this.activeTab = 0;
    this.showSheet = '';
    this.toast('已抹除全部本地数据');
  }

  private async restoreDemo(): Promise<void> {
    await this.store.restoreDemo();
    this.activeTab = 0;
    this.toast('已恢复演示数据');
  }

  private previewPrivacy(): void {
    this.showPrivacyPreview = true;
  }

  private submitFeedback(text: string): void {
    this.showSheet = '';
    this.store.addAudit('settings', '收到用户反馈', `${text.length} 字 · 已本地记录待上报`, 'L1_LOW');
    this.toast('感谢反馈，我们已收到');
  }

  // ------------------------------------------------------------ layout helpers

  private wide(): boolean {
    return Layout.useSidebar(this.store.currentBreakpoint);
  }

  private rail(): boolean {
    return Layout.isRail(this.store.currentBreakpoint) || this.sidebarCollapsed;
  }

  private sidebarWidth(): number {
    return Layout.sidebarWidth(this.store.currentBreakpoint, this.sidebarCollapsed);
  }

  private toggleSidebar(): void {
    if (Layout.isWide(this.store.currentBreakpoint)) {
      this.sidebarCollapsed = !this.sidebarCollapsed;
    }
  }

  private tabIcon(index: number): Resource {
    if (index === 0) return $r('app.media.ic_bolt');
    if (index === 1) return $r('app.media.ic_grid');
    return $r('app.media.ic_gear');
  }

  @Builder
  navItem(index: number, label: string) {
    Row({ space: 12 }) {
      Image(this.tabIcon(index))
        .width(18)
        .height(18)
        .fillColor(this.activeTab === index ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
      if (!this.rail()) {
        Text(label)
          .fontSize(14)
          .fontWeight(this.activeTab === index ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.activeTab === index ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
          .maxLines(1)
      }
    }
    .width('100%')
    .height(44)
    .padding({ left: this.rail() ? 0 : 14, right: this.rail() ? 0 : 14 })
    .borderRadius(12)
    .justifyContent(this.rail() ? FlexAlign.Center : FlexAlign.Start)
    .backgroundColor(this.activeTab === index
      ? $r('app.color.fill_subtle')
      : (this.hoverNav === index ? $r('app.color.fill_subtle') : Color.Transparent))
    .onHover((isHover: boolean) => {
      this.hoverNav = isHover ? index : -1;
    })
    .onClick(() => {
      VoiceInputService.stop();
      this.activeTab = index;
    })
  }

  @Builder
  deviceCard() {
    if (!this.rail()) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          StatusDot({
            tone: this.store.currentDevice() === null || !this.store.currentDevice()!.isOnline() ? 'muted' : 'online'
          })
          Text(this.store.currentDevice() !== null ? this.store.currentDevice()!.deviceName : '未配对电脑')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Blank()
          if (this.store.currentDevice() !== null) {
            Text(this.store.currentDevice()!.modeLabel())
              .fontSize(10)
              .fontColor($r('app.color.text_secondary'))
          }
        }
        .width('100%')

        Row({ space: 6 }) {
          Text(this.store.currentDevice() !== null ?
            `${this.store.currentDevice()!.platformLabel()} · ${Formatters.rtt(this.store.currentDevice()!.rttMs)}` : '扫码配对后开始派活')
            .fontSize(10)
            .fontColor($r('app.color.text_muted'))
            .maxLines(1)
            .layoutWeight(1)
          Text('切换')
            .fontSize(11)
            .fontColor($r('app.color.text_primary'))
        }
        .width('100%')
      }
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .onClick(() => {
        this.showSheet = 'devices';
      })
    } else {
      Button({ type: ButtonType.Circle }) {
        StatusDot({
          tone: this.store.currentDevice() === null || !this.store.currentDevice()!.isOnline() ? 'muted' : 'online',
          dotSize: 8
        })
      }
      .width(38)
      .height(38)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: 0.5, color: $r('app.color.border_subtle') })
      .accessibilityText('切换受控设备')
      .onClick(() => {
        this.showSheet = 'devices';
      })
    }
  }

  @Builder
  proCard() {
    if (!this.rail()) {
      Row({ space: 10 }) {
        Column() {
          Image($r('app.media.ic_pro'))
            .width(15)
            .height(15)
            .fillColor($r('app.color.action_primary_fg'))
        }
        .width(30)
        .height(30)
        .borderRadius(9)
        .backgroundColor($r('app.color.action_primary_bg'))
        .justifyContent(FlexAlign.Center)

        Column({ space: 1 }) {
          Text(this.store.isPro ? 'Pro 已激活' : '升级 Pro')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
          Text(this.store.isPro ? '五台电脑 · 无限任务' : '¥24/月 · ¥138/年')
            .fontSize(10)
            .fontColor($r('app.color.text_secondary'))
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Chevron()
      }
      .width('100%')
      .padding(10)
      .borderRadius(12)
      .backgroundColor($r('app.color.bg_elevated'))
      .onClick(() => this.openPro())
    }
  }

  @Builder
  sidebar() {
    Column({ space: 8 }) {
      Row() {
        BrandMark({
          markSize: 32,
          showName: !this.rail(),
          onTap: () => this.toggleSidebar()
        })
        Blank()
        if (Layout.isWide(this.store.currentBreakpoint)) {
          Image(this.sidebarCollapsed ? $r('app.media.ic_chevron_right') : $r('app.media.ic_chevron_left'))
            .width(16)
            .height(16)
            .fillColor($r('app.color.text_muted'))
            .accessibilityText(this.sidebarCollapsed ? '展开侧栏' : '收起侧栏')
            .onClick(() => this.toggleSidebar())
        }
      }
      .width('100%')
      .padding({ left: this.rail() ? 0 : 4, right: this.rail() ? 0 : 4, top: 6, bottom: 10 })
      .justifyContent(this.rail() ? FlexAlign.Center : FlexAlign.Start)

      this.navItem(0, '派活')
      this.navItem(1, '能力')
      this.navItem(2, '设置')

      Blank()

      if (!this.rail()) {
        Row({ space: 6 }) {
          Image($r('app.media.ic_spark'))
            .width(13)
            .height(13)
            .fillColor($r('app.color.text_secondary'))
          Text('小艺语音派活')
            .fontSize(11)
            .fontColor($r('app.color.text_secondary'))
          Blank()
          Chevron()
        }
        .width('100%')
        .padding({ left: 4, right: 4, top: 8, bottom: 8 })
        .onClick(() => {
          this.showSheet = 'xiaoyi';
        })
      }

      this.proCard()
      this.deviceCard()
    }
    .width(this.sidebarWidth())
    .height('100%')
    .padding(this.rail() ? 10 : 12)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: { right: 0.5 }, color: $r('app.color.border_subtle') })
    .animation({ duration: 180, curve: Curve.EaseOut })
  }

  @Builder
  bottomTab(index: number, label: string) {
    Column({ space: 3 }) {
      Image(this.tabIcon(index))
        .width(24)
        .height(24)
        .fillColor(this.activeTab === index ? $r('app.color.text_primary') : $r('app.color.text_muted'))
      Text(label)
        .fontSize(11)
        .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.activeTab === index ? $r('app.color.text_primary') : $r('app.color.text_muted'))
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .onClick(() => {
      VoiceInputService.stop();
      this.activeTab = index;
    })
  }

  @Builder
  phoneTabBar() {
    Column() {
      Row() {
        this.bottomTab(0, '派活')
        this.bottomTab(1, '能力')
        this.bottomTab(2, '设置')
      }
      .width('100%')
      .height(Layout.TAB_BAR_HEIGHT)
      .backgroundColor($r('app.color.bg_surface'))
      .border({ width: { top: 0.5 }, color: $r('app.color.border_subtle') })

      Row() {
        Row()
          .width(134)
          .height(5)
          .borderRadius(2.5)
          .backgroundColor($r('app.color.text_muted'))
          .opacity(0.55)
      }
      .width('100%')
      .height(Layout.HOME_BAR_HEIGHT)
      .backgroundColor($r('app.color.bg_surface'))
      .justifyContent(FlexAlign.Center)
      .accessibilityText('打开小艺意图')
      .onClick(() => {
        this.showSheet = 'xiaoyi';
      })
    }
    .width('100%')
  }

  @Builder
  tabContent() {
    Stack() {
      Column() {
        DispatchView({
          breakpoint: this.store.currentBreakpoint,
          onDispatchTemplate: (templateId: string) => this.dispatchTemplate(templateId),
          onDispatchPrompt: (prompt: string) => this.dispatchPrompt(prompt),
          onOpenDevices: () => {
            this.showSheet = 'devices';
          },
          onOpenE2ee: () => {
            this.showSheet = 'e2ee';
          },
          onOpenPairing: () => this.openPairing(),
          onOpenPlan: () => {
            if (this.store.task !== null) this.showSheet = 'plan';
          },
          onOpenTask: (taskId: string) => this.openTask(taskId),
          onOpenApproval: () => {
            if (this.store.task !== null && this.store.task.status === 'awaiting_risk_approval') {
              this.showSheet = 'approval';
            } else if (this.store.task !== null) {
              this.openTask(this.store.task.taskId);
            }
          },
          onKill: () => this.abortTask(),
          onSnapshot: () => this.takeSnapshot(),
          onClear: () => this.store.clearCurrentTask(),
          onArtifact: (artifact: TaskArtifact) => this.openArtifact(artifact),
          onOpenHistory: () => this.openHistory(),
          onRestoreDemo: () => {
            this.restoreDemo();
          }
        })
      }
      .width('100%')
      .height('100%')
      .visibility(this.activeTab === 0 ? Visibility.Visible : Visibility.None)

      Column() {
        CapabilitiesView({
          breakpoint: this.store.currentBreakpoint,
          onRunWorkflow: (templateId: string) => {
            this.activeTab = 0;
            this.dispatchTemplate(templateId);
          },
          onOpenMcp: (toolId: string) => {
            this.selectedMcpId = toolId;
            this.showSheet = 'mcp';
          },
          onOpenE2ee: () => {
            this.showSheet = 'e2ee';
          },
          onRequirePro: () => this.openPro()
        })
      }
      .width('100%')
      .height('100%')
      .visibility(this.activeTab === 1 ? Visibility.Visible : Visibility.None)

      Column() {
        SettingsView({
          breakpoint: this.store.currentBreakpoint,
          onOpenPro: () => this.openPro(),
          onOpenModel: () => this.openModel(),
          onOpenCerts: () => {
            this.showSheet = 'certs';
          },
          onOpenPermissions: () => {
            this.showSheet = 'permissions';
          },
          onPreviewPrivacy: () => this.previewPrivacy(),
          onExportBackup: () => {
            this.exportBackup();
          },
          onOpenAudit: () => this.openAudit(),
          onWipe: () => {
            this.showWipeConfirm = true;
          },
          onOpenLegal: (docType: string) => this.openLegal(docType),
          onOpenFeedback: () => {
            this.showSheet = 'feedback';
          },
          onOpenE2ee: () => {
            this.showSheet = 'e2ee';
          },
          onOpenPairing: () => this.openPairing(),
          onRestoreDemo: () => {
            this.restoreDemo();
          }
        })
      }
      .width('100%')
      .height('100%')
      .visibility(this.activeTab === 2 ? Visibility.Visible : Visibility.None)
    }
    .width('100%')
    .height('100%')
  }

  private selectedMcp(): McpTool | null {
    for (let i = 0; i < this.store.mcpTools.length; i++) {
      if (this.store.mcpTools[i].id === this.selectedMcpId) return this.store.mcpTools[i];
    }
    return null;
  }

  private sheetVisible(): boolean {
    return this.showSheet !== '';
  }

  private sheetHeight(): number {
    const h = this.store.windowHeightVp;
    if (this.showSheet === 'approval') return Math.min(760, Math.max(520, h * 0.9));
    if (this.showSheet === 'plan') return Math.min(660, Math.max(460, h * 0.82));
    if (this.showSheet === 'artifact') return Math.min(680, Math.max(440, h * 0.8));
    if (this.showSheet === 'feedback') return Math.min(460, Math.max(360, h * 0.6));
    if (this.showSheet === 'devices' || this.showSheet === 'certs' || this.showSheet === 'mcp' ||
      this.showSheet === 'xiaoyi') {
      return Math.min(680, Math.max(360, h * 0.74));
    }
    return Math.min(560, Math.max(340, h * 0.62));
  }

  @Builder
  sheetContent() {
    Scroll() {
      Column() {
        if (this.showSheet === 'plan') {
      PlanSheet({
        task: this.store.task,
        device: this.store.currentDevice(),
        onConfirm: (taskId: string) => this.confirmPlan(taskId),
        onCancel: () => this.cancelPlan()
      })
    } else if (this.showSheet === 'approval') {
      ApprovalSheet({
        task: this.store.task,
        approval: this.store.task !== null ? this.store.task.approval : null,
        bioRequired: this.store.settings.bioAuthRequired,
        onApprove: (approvalId: string) => {
          const ok = this.store.approveApproval(approvalId);
          this.toast(ok ? '已批准，电脑端继续执行' : '审批已失效');
        },
        onSkip: (approvalId: string) => {
          this.store.skipApproval(approvalId);
          this.toast('已跳过高危步骤');
        },
        onAbort: () => this.abortTask(),
        onResolved: () => {
          this.showSheet = '';
        }
      })
    } else if (this.showSheet === 'artifact') {
      ArtifactSheet({
        artifact: this.artifact,
        onClose: () => {
          this.showSheet = '';
        }
      })
    } else if (this.showSheet === 'devices') {
      DeviceSheet({
        devices: this.store.devices,
        currentId: this.store.currentDeviceId,
        onSelect: (deviceId: string) => {
          this.store.switchDevice(deviceId);
          this.showSheet = '';
          const device = this.store.currentDevice();
          this.toast(device !== null ? `已切换至 ${device.deviceName}` : '已切换');
        },
        onPair: () => this.openPairing(),
        onManage: () => {
          this.showSheet = 'certs';
        }
      })
    } else if (this.showSheet === 'certs') {
      CertificatesSheet({
        devices: this.store.devices,
        onRevoke: (deviceId: string) => {
          this.store.revokeDevice(deviceId);
          this.toast('已吊销该设备证书');
        }
      })
    } else if (this.showSheet === 'e2ee') {
      E2eeSheet()
    } else if (this.showSheet === 'permissions') {
      PermissionsSheet()
    } else if (this.showSheet === 'mcp') {
      McpDetailSheet({
        tool: this.selectedMcp(),
        onToggle: (enabled: boolean) => {
          this.store.setMcpEnabled(this.selectedMcpId, enabled);
          this.toast(enabled ? '已启用该 MCP 工具' : '已停用该 MCP 工具');
        }
      })
    } else if (this.showSheet === 'xiaoyi') {
      XiaoyiSheet({
        onDispatch: (templateId: string) => {
          this.showSheet = '';
          this.dispatchTemplate(templateId);
        }
      })
    } else if (this.showSheet === 'feedback') {
      FeedbackSheet({
        onSubmit: (text: string) => this.submitFeedback(text)
      })
        }
      }
      .width('100%')
      .padding({ top: 8 })
    }
      .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  splash() {
    Column({ space: 14 }) {
      BrandMark({ markSize: 52 })
      LoadingProgress()
        .width(22)
        .height(22)
        .color($r('app.color.text_secondary'))
      Text('正在建立端到端加密信道…')
        .fontSize(12)
        .fontColor($r('app.color.text_muted'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor($r('app.color.bg_canvas'))
  }

  @Builder
  privacyPreviewSheet() {
    PrivacyConsentDialog({
      onAccept: () => {
        this.showPrivacyPreview = false;
        this.toast('已完成合规授权预览');
      },
      onDecline: () => {
        this.showPrivacyPreview = false;
      },
      onOpenDoc: (docType: string) => {
        this.showPrivacyPreview = false;
        this.openLegal(docType);
      }
    })
  }

  @Builder
  privacyGateSheet() {
    PrivacyConsentDialog({
      onAccept: () => {
        this.store.acceptPrivacyPolicy();
      },
      onDecline: () => {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        context.terminateSelf();
      },
      onOpenDoc: (docType: string) => this.openLegal(docType)
    })
  }

  build() {
    Stack() {
      if (!this.store.initialized) {
        this.splash()
      } else if (this.wide()) {
        Row() {
          this.sidebar()
          Column() {
            this.tabContent()
          }
          .layoutWeight(1)
          .height('100%')
          .padding({ top: 2, bottom: 0 })
        }
        .width('100%')
        .height('100%')
      } else {
        Column() {
          Column() {
            this.tabContent()
          }
          .layoutWeight(1)
          .width('100%')

          this.phoneTabBar()
        }
        .width('100%')
        .height('100%')
      }

      if (this.showWipeConfirm) {
        ConfirmDialog({
          title: '抹除全部本地数据？',
          message: '将销毁设备证书、BYOK 密钥、任务记录与审计日志，且不可撤销。电脑端文件不受影响。',
          confirmLabel: '确认抹除',
          danger: true,
          onConfirm: () => {
            this.wipeAll();
          },
          onCancel: () => {
            this.showWipeConfirm = false;
          }
        })
      }

      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.showPrivacyPreview && this.store.privacyAccepted, this.privacyPreviewSheet(), {
          height: '86%',
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_surface')
        })
      Stack()
        .width(1)
        .height(1)
        .opacity(0)
        .bindSheet(this.store.initialized && !this.store.privacyAccepted, this.privacyGateSheet(), {
          height: '86%',
          dragBar: true,
          showClose: false,
          preferType: SheetType.BOTTOM,
          backgroundColor: $r('app.color.bg_surface')
        })

    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.bg_canvas'))
    .bindSheet(this.sheetVisible(), this.sheetContent(), {
      height: this.sheetHeight(),
      dragBar: true,
      backgroundColor: $r('app.color.bg_surface'),
      preferType: this.store.currentBreakpoint === 'sm' ? SheetType.BOTTOM : SheetType.CENTER,
      width: this.store.currentBreakpoint === 'sm' ? undefined : 580,
      onDisappear: () => {
        this.showSheet = '';
      }
    })

  }
}
