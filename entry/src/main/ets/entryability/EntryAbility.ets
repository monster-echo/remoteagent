import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { preferences } from '@kit.ArkData';
import { display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants, BreakpointType } from '../common/Constants';
import { Layout } from '../common/Layout';
import { AppSettings, AppSettingsSnapshot, ThemeMode } from '../common/Types';
import { ThemeManager } from '../common/ThemeManager';
import { AppStore } from '../services/AppStore';

const DOMAIN = 0x0001;

/**
 * 应用入口：首帧主题、窗口断点、实况窗/服务卡片的外部唤起都在这里收口。
 */
export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private storeReady: boolean = false;
  private flushing: boolean = false;
  private pendingMenuCode: string = '';
  private pendingTemplateId: string = '';
  private pendingTaskId: string = '';

  private readSavedTheme(): ThemeMode {
    try {
      const store = preferences.getPreferencesSync(this.context, { name: AppConstants.PREFS_NAME });
      const raw = store.getSync(AppConstants.SETTINGS_KEY, '') as string;
      if (!raw) return 'system';
      const settings = AppSettings.fromSnapshot(JSON.parse(raw) as AppSettingsSnapshot);
      return settings.themeMode;
    } catch (_e) {
      return 'system';
    }
  }

  private updateBreakpoint(widthPx: number, heightPx: number = 0): void {
    try {
      const d = display.getDefaultDisplaySync();
      const density = d.densityPixels > 0 ? d.densityPixels : 2;
      const widthVp = widthPx / density;
      const heightVp = heightPx > 0 ? (heightPx / density) : 780;
      const isLandscape = heightPx > 0 ? (widthPx > heightPx) : (widthVp >= 600);
      const bp: BreakpointType = Layout.resolveBreakpoint(widthVp, AppStore.getInstance().currentBreakpoint);
      AppStorage.setOrCreate('currentBreakpoint', bp);
      AppStorage.setOrCreate('windowWidthVp', Math.round(widthVp));
      AppStorage.setOrCreate('windowHeightVp', Math.round(heightVp));
      AppStorage.setOrCreate('isLandscape', isLandscape);
      AppStore.getInstance().updateWindow(widthVp, heightVp, bp, isLandscape);
      hilog.debug(DOMAIN, 'RemoteAbility', 'layout bp=%{public}s width=%{public}d height=%{public}d',
        bp, Math.round(widthVp), Math.round(heightVp));
    } catch (_e) {
      AppStorage.setOrCreate('currentBreakpoint', 'sm');
      AppStorage.setOrCreate('isLandscape', false);
      AppStore.getInstance().updateWindow(360, 780, 'sm', false);
    }
  }

  private applyWindowLimits(win: window.Window): void {
    const type: string = deviceInfo.deviceType;
    if (type !== '2in1' && type !== 'tablet') return;
    try {
      const d = display.getDefaultDisplaySync();
      const density = d.densityPixels > 0 ? d.densityPixels : 2;
      const limits: window.WindowLimits = {
        minWidth: Math.round(360 * density),
        minHeight: Math.round(480 * density)
      };
      win.setWindowLimits(limits).catch(() => {});
    } catch (_e) {
      // Non-fatal
    }
  }

  private readParam(want: Want, key: string): string {
    if (!want.parameters) return '';
    const value: Object | undefined = want.parameters[key];
    if (typeof value === 'string') return value;
    if (typeof value === 'number') return `${value}`;
    return '';
  }

  private intakeIntent(want: Want): void {
    const menuCode = this.readParam(want, 'menuCode');
    if (!menuCode) return;
    this.pendingMenuCode = menuCode;
    this.pendingTemplateId = this.readParam(want, 'templateId');
    this.pendingTaskId = this.readParam(want, 'taskId');
    hilog.info(DOMAIN, 'RemoteAbility', 'intake menu=%{public}s template=%{public}s task=%{public}s',
      this.pendingMenuCode, this.pendingTemplateId, this.pendingTaskId);
  }

  /** Store 初始化完成后，把卡片 / 实况窗点击送进来的意图交给 Index。 */
  private flushIntents(): void {
    if (!this.storeReady || this.flushing) return;
    const code = this.pendingMenuCode;
    if (!code) return;
    this.flushing = true;
    const store = AppStore.getInstance();
    try {
      if (code === 'dispatch' && this.pendingTemplateId) {
        store.requestWidgetDispatch(this.pendingTemplateId);
      } else if (code === 'liveview' && this.pendingTaskId) {
        store.requestLiveViewRoute(this.pendingTaskId);
      }
    } finally {
      this.pendingMenuCode = '';
      this.pendingTemplateId = '';
      this.pendingTaskId = '';
      this.flushing = false;
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'RemoteAbility', 'onCreate');
    AppStorage.setOrCreate('currentBreakpoint', 'sm');
    ThemeManager.init(this.context.getApplicationContext(), null);
    const bootTheme = this.readSavedTheme();
    ThemeManager.applyMode(bootTheme);
    this.intakeIntent(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.intakeIntent(want);
    this.flushIntents();
  }

  private setupWindowStage(windowStage: window.WindowStage): void {
    ThemeManager.init(this.context.getApplicationContext(), null);

    windowStage.getMainWindow((err, win) => {
      const errCode = err ? err.code : 0;
      if (errCode === 0 && win) {
        this.mainWindow = win;
        ThemeManager.init(this.context.getApplicationContext(), win);
        ThemeManager.applyMode(this.readSavedTheme());
        this.applyWindowLimits(win);
        try {
          const props = win.getWindowProperties();
          this.updateBreakpoint(props.windowRect.width, props.windowRect.height);
          win.on('windowSizeChange', (size) => {
            this.updateBreakpoint(size.width, size.height);
          });
        } catch (_e) {
          // Non-fatal
        }
      }
    });

    AppStore.getInstance().init(this.context).then(() => {
      this.storeReady = true;
      this.flushing = false;
      ThemeManager.applyMode(AppStore.getInstance().settings.themeMode);
      this.flushIntents();
    }).catch((e: Error) => {
      hilog.error(DOMAIN, 'RemoteAbility', 'store init failed: %{public}s', e.message);
    });

    // setColorMode 到资源限定词生效之间有 1–2 帧延迟，等系统配置稳定再放页面。
    setTimeout(() => {
      windowStage.loadContent('pages/Index', (err) => {
        if (err.code) {
          hilog.error(DOMAIN, 'RemoteAbility', 'Failed to load Index: %{public}s', JSON.stringify(err));
        }
      });
    }, 320);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'RemoteAbility', 'onWindowStageCreate');
    this.setupWindowStage(windowStage);
  }

  onWindowStageRestore(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, 'RemoteAbility', 'onWindowStageRestore');
    this.setupWindowStage(windowStage);
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow) {
      try {
        this.mainWindow.off('windowSizeChange');
      } catch (_e) {
        // Ignore
      }
      this.mainWindow = null;
    }
  }
}
