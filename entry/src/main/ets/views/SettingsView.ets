import { BreakpointType, AppConstants } from '../common/Constants';
import { Formatters } from '../common/Formatters';
import { Layout } from '../common/Layout';
import { ThemeMode } from '../common/Types';
import { AppStore } from '../services/AppStore';
import { GroupCard, ListRow, SectionHeader, ToggleRow } from '../components/CommonUi';
import { TabHeader } from '../components/NavHeader';

/** Tab 3「设置」：会员、通用、隐私、关于四组原生列表。 */
@ComponentV2
export struct SettingsView {
  @Param breakpoint: BreakpointType = 'sm';
  @Param onOpenPro: () => void = () => {};
  @Param onOpenCerts: () => void = () => {};
  @Param onOpenPermissions: () => void = () => {};
  @Param onPreviewPrivacy: () => void = () => {};
  @Param onExportBackup: () => void = () => {};
  @Param onOpenAudit: () => void = () => {};
  @Param onWipe: () => void = () => {};
  @Param onOpenLegal: (docType: string) => void = (_docType: string) => {};
  @Param onOpenFeedback: () => void = () => {};
  @Param onOpenE2ee: () => void = () => {};
  @Param onOpenPairing: () => void = () => {};
  @Param onReconnect: () => void = () => {};
  @Local store: AppStore = AppStore.getInstance();

  private themeLabel(): string {
    if (this.store.settings.themeMode === 'dark') return '深色';
    if (this.store.settings.themeMode === 'light') return '浅色';
    return '跟随系统';
  }

  private cycleTheme(): void {
    const current: ThemeMode = this.store.settings.themeMode;
    const next: ThemeMode = current === 'system' ? 'light' : (current === 'light' ? 'dark' : 'system');
    this.store.setThemeMode(next);
  }

  private certLabel(): string {
    return this.store.devices.length > 0 ? `${this.store.devices.length} 台已配对` : '未配对';
  }

  private bridgeLabel(): string {
    if (this.store.bridgeState === 'online') return '电脑在线';
    if (this.store.bridgeState === 'connecting') return '连接中';
    if (this.store.bridgeState === 'offline') return '重连中';
    if (this.store.bridgeState === 'error') return '需重新配对';
    return '未连接';
  }

  @Builder
  membershipRows() {
    ListRow({
      title: '随手派 Pro',
      subtitle: '更多电脑 · 自动化 · 优先支持',
      value: this.store.proLabel(),
      last: true,
      onTap: () => this.onOpenPro()
    })
  }

  @Builder
  deviceRows() {
    ListRow({
      title: '电脑连接',
      subtitle: this.store.bridgeState === 'online' ?
        `DeepSeek Harness · ${this.store.bridgeLatency > 0 ? `${this.store.bridgeLatency}ms` : '插件已连接'}` :
        'DeepSeek Harness · 等待连接',
      value: this.bridgeLabel(),
      onTap: () => this.onReconnect()
    })
    ListRow({
      title: '已配对电脑',
      subtitle: '设备令牌存于 HUKS · 可单方面移除',
      value: this.certLabel(),
      onTap: () => this.onOpenCerts()
    })
    ListRow({
      title: '连接新电脑',
      subtitle: '扫描电脑端控制台二维码，端到端加密',
      value: '',
      last: true,
      onTap: () => this.onOpenPairing()
    })
  }

  @Builder
  generalRows() {
    ListRow({
      title: '外观',
      subtitle: '浅色 / 深色 / 跟随系统实时联动',
      value: this.themeLabel(),
      onTap: () => this.cycleTheme()
    })
    ToggleRow({
      title: '实况窗通知',
      subtitle: '锁屏与状态栏展示任务进度与待审批',
      value: this.store.settings.liveViewEnabled,
      onChange: (value: boolean) => this.store.setLiveViewEnabled(value)
    })
    ToggleRow({
      title: '高危命令强制生物验证',
      subtitle: '删除、外发、非白名单命令需指纹 / 人脸',
      value: this.store.settings.bioAuthRequired,
      onChange: (value: boolean) => this.store.setBioAuthRequired(value)
    })
    ListRow({
      title: '端到端加密',
      subtitle: 'AES-256-GCM · 密钥仅存手机与电脑',
      value: this.store.bridgeState === 'online' ? '已启用' : '待连接',
      last: true,
      onTap: () => this.onOpenE2ee()
    })
  }

  @Builder
  privacyRows() {
    ListRow({
      title: '系统权限管理',
      subtitle: '麦克风 / 相机 / 生物识别 / 网络',
      value: '最小授权',
      onTap: () => this.onOpenPermissions()
    })
    ListRow({
      title: '隐私合规弹窗预览',
      subtitle: '华为应用市场标准首启弹窗',
      value: '',
      onTap: () => this.onPreviewPrivacy()
    })
    ListRow({
      title: '导出本地备份',
      subtitle: this.store.settings.lastBackupAt > 0 ?
        `上次导出 ${Formatters.relative(this.store.settings.lastBackupAt)}` : '配置 + 设备令牌，HUKS 加密',
      value: '.rabak',
      onTap: () => this.onExportBackup()
    })
    ListRow({
      title: '审计日志',
      subtitle: '本地滚动哈希链 · 默认保留 30 天',
      value: `${this.store.auditLogs.length} 条`,
      onTap: () => this.onOpenAudit()
    })
    ListRow({
      title: '抹除全部本地数据',
      subtitle: '销毁设备令牌、密钥与任务记录，不可撤销',
      danger: true,
      last: true,
      onTap: () => this.onWipe()
    })
  }

  @Builder
  aboutRows() {
    ListRow({
      title: '用户协议',
      value: '',
      onTap: () => this.onOpenLegal('agreement')
    })
    ListRow({
      title: '隐私政策',
      value: '',
      onTap: () => this.onOpenLegal('privacy')
    })
    ListRow({
      title: '个人信息收集清单',
      value: '',
      onTap: () => this.onOpenLegal('pi-list')
    })
    ListRow({
      title: '第三方信息共享清单',
      value: '0 广告 SDK',
      onTap: () => this.onOpenLegal('sdk-list')
    })
    ListRow({
      title: '意见反馈',
      value: '',
      onTap: () => this.onOpenFeedback()
    })
    ListRow({
      title: '运行模式',
      subtitle: '手机只发任务与审批；电脑端 DSH 在工作区内执行',
      value: this.store.bridgeState === 'online' ? '远程已连接' : '等待连接',
      last: true,
      showChevron: false
    })
  }

  build() {
    Column() {
      Column() {
        TabHeader({
          title: '设置',
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: Layout.contentMax(this.breakpoint) })

      Scroll() {
        Column({ space: 2 }) {
          SectionHeader({ title: '会员', inset: 4 })
          GroupCard() {
            this.membershipRows()
          }

          SectionHeader({ title: '设备与连接', inset: 4 })
          GroupCard() {
            this.deviceRows()
          }

          SectionHeader({ title: '通用', inset: 4 })
          GroupCard() {
            this.generalRows()
          }

          SectionHeader({ title: '隐私与数据安全', inset: 4 })
          GroupCard() {
            this.privacyRows()
          }

          SectionHeader({ title: '关于与法律信息', inset: 4 })
          GroupCard() {
            this.aboutRows()
          }

          Text(AppConstants.ICP_LABEL)
            .fontSize(11)
            .fontColor($r('app.color.text_muted'))
            .textAlign(TextAlign.Center)
            .width('100%')
            .margin({ top: 22, bottom: 24 })
        }
        .width('100%')
        .constraintSize({ maxWidth: Layout.readingMax(this.breakpoint) })
        .padding({ left: Layout.gutter(this.breakpoint), right: Layout.gutter(this.breakpoint) })
      }
      .align(Alignment.Top)
      .layoutWeight(1)
      .width('100%')
      .constraintSize({ maxWidth: Layout.readingMax(this.breakpoint) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  proBanner() {
    Row({ space: 10 }) {
      Column() {
        Image($r('app.media.ic_pro'))
          .width(18)
          .height(18)
          .fillColor($r('app.color.action_primary_fg'))
      }
      .width(38)
      .height(38)
      .borderRadius(12)
      .backgroundColor($r('app.color.action_primary_bg'))
      .justifyContent(FlexAlign.Center)

      Column({ space: 2 }) {
        Text(this.store.isPro ? '随手派 Pro 已激活' : '升级随手派 Pro')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text_primary'))
        Text(this.store.isPro ? '更多电脑 · 自动化 · 优先支持' : '¥24/月 或 ¥138/年 · 核心遥控能力免费')
          .fontSize(11)
          .fontColor($r('app.color.text_secondary'))
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(this.store.isPro ? '已开通' : '查看权益')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(14)
        .backgroundColor($r('app.color.fill_subtle'))
    }
    .width('100%')
    .padding(14)
    .margin({ top: 2, bottom: 4 })
    .borderRadius(16)
    .backgroundColor($r('app.color.bg_surface'))
    .border({ width: 0.5, color: $r('app.color.border_subtle') })
    .onClick(() => this.onOpenPro())
  }
}
