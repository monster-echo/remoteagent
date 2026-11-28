import { common, Configuration, ConfigurationConstant, EnvironmentCallback } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ThemeMode } from './Types';

/**
 * 全局主题管理：把用户偏好（跟随系统/浅色/深色）落到 ApplicationContext.setColorMode，
 * resources/base 与 resources/dark 的 color.json 随之刷新整棵 ArkUI 树；
 * 窗口底色与系统栏颜色在配置变更落地后（EnvironmentCallback）同步。
 */
export class ThemeManager {
  private static appContext: common.ApplicationContext | null = null;
  private static mainWindow: window.Window | null = null;
  private static effectiveDark: boolean | null = null;

  static init(appContext: common.ApplicationContext, mainWindow: window.Window | null): void {
    ThemeManager.appContext = appContext;
    ThemeManager.mainWindow = mainWindow;
    try {
      const envCallback: EnvironmentCallback = {
        onConfigurationUpdated: (config: Configuration) => {
          hilog.info(0x0001, 'RemoteTheme', 'config colorMode=%{public}d', config.colorMode ?? -1);
          ThemeManager.onEffectiveModeChanged(config);
        },
        onMemoryLevel: () => {
        }
      };
      appContext.on('environment', envCallback);
    } catch (_e) {
      // Non-fatal
    }
  }

  static applyMode(mode: ThemeMode): void {
    const colorMode = mode === 'light'
      ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      : mode === 'dark'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
        : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    try {
      ThemeManager.appContext?.setColorMode(colorMode);
    } catch (_e) {
      // Non-fatal
    }
    if (mode === 'light') {
      ThemeManager.effectiveDark = false;
      ThemeManager.applyChrome(false);
    } else if (mode === 'dark') {
      ThemeManager.effectiveDark = true;
      ThemeManager.applyChrome(true);
    } else {
      ThemeManager.effectiveDark = null;
      ThemeManager.restoreChrome();
    }
    AppStorage.setOrCreate('themeMode', mode);
  }

  private static onEffectiveModeChanged(config: Configuration): void {
    if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK) {
      ThemeManager.effectiveDark = true;
      ThemeManager.applyChrome(true);
    } else if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      ThemeManager.effectiveDark = false;
      ThemeManager.applyChrome(false);
    } else {
      ThemeManager.restoreChrome();
    }
  }

  static restoreChrome(): void {
    ThemeManager.applyChrome(ThemeManager.resolveDark());
  }

  private static resolveDark(): boolean {
    if (ThemeManager.effectiveDark !== null) return ThemeManager.effectiveDark;
    const rm = ThemeManager.appContext?.resourceManager;
    if (rm) {
      try {
        return ThemeManager.toHex(rm.getColorSync($r('app.color.bg_canvas'))) !== '#FAFAFA';
      } catch (_e) {
        // fall through
      }
    }
    return false;
  }

  private static applyChrome(dark: boolean): void {
    const win = ThemeManager.mainWindow;
    if (!win) return;
    const bg = dark ? '#09090B' : '#FAFAFA';
    const fg = dark ? '#FAFAFA' : '#09090B';
    try {
      win.setWindowBackgroundColor(bg);
      win.setWindowSystemBarProperties({
        statusBarColor: bg,
        statusBarContentColor: fg,
        navigationBarColor: bg,
        navigationBarContentColor: fg
      }).catch(() => {});
    } catch (_e) {
      // Non-fatal
    }
  }

  private static toHex(argb: number): string {
    return '#' + (argb & 0xFFFFFF).toString(16).padStart(6, '0').toUpperCase();
  }
}
