import { BreakpointType } from './Constants';

/**
 * 大屏适配统一尺规。
 *
 * sm  手机竖屏 / 小窗
 * md  平板竖屏、折叠屏展开窄态（侧栏收成图标轨）
 * lg  平板横屏、PC 窄窗
 * xl  鸿蒙 PC / 2in1 宽窗
 */
export class Layout {
  static readonly BP_MD: number = 600;
  static readonly BP_LG: number = 840;
  static readonly BP_XL: number = 1440;
  static readonly BP_HYSTERESIS: number = 16;

  static readonly RAIL_WIDTH: number = 78;
  static readonly SIDEBAR_LG: number = 244;
  static readonly SIDEBAR_XL: number = 260;
  static readonly TAB_BAR_HEIGHT: number = 56;
  static readonly HOME_BAR_HEIGHT: number = 20;

  static breakpointFor(widthVp: number): BreakpointType {
    if (widthVp >= Layout.BP_XL) return 'xl';
    if (widthVp >= Layout.BP_LG) return 'lg';
    if (widthVp >= Layout.BP_MD) return 'md';
    return 'sm';
  }

  static resolveBreakpoint(widthVp: number, current: BreakpointType): BreakpointType {
    const next = Layout.breakpointFor(widthVp);
    if (next === current) return current;
    const boundary = Math.max(Layout.boundaryOf(current), Layout.boundaryOf(next));
    return Math.abs(widthVp - boundary) < Layout.BP_HYSTERESIS ? current : next;
  }

  private static boundaryOf(bp: BreakpointType): number {
    if (bp === 'xl') return Layout.BP_XL;
    if (bp === 'lg') return Layout.BP_LG;
    if (bp === 'md') return Layout.BP_MD;
    return 0;
  }

  static isWide(bp: BreakpointType): boolean {
    return bp === 'lg' || bp === 'xl';
  }

  static isRail(bp: BreakpointType): boolean {
    return bp === 'md';
  }

  static useSidebar(bp: BreakpointType): boolean {
    return bp !== 'sm';
  }

  static sidebarWidth(bp: BreakpointType, collapsed: boolean): number {
    if (bp === 'xl') return collapsed ? Layout.RAIL_WIDTH : Layout.SIDEBAR_XL;
    if (bp === 'lg') return collapsed ? Layout.RAIL_WIDTH : Layout.SIDEBAR_LG;
    return Layout.RAIL_WIDTH;
  }

  static gutter(bp: BreakpointType): number {
    if (bp === 'xl') return 40;
    if (bp === 'lg') return 32;
    if (bp === 'md') return 24;
    return 16;
  }

  static contentMax(bp: BreakpointType): number {
    if (bp === 'xl') return 1180;
    if (bp === 'lg') return 1000;
    if (bp === 'md') return 820;
    return 620;
  }

  static readingMax(bp: BreakpointType): number {
    return bp === 'sm' ? 620 : 760;
  }

  static listMax(bp: BreakpointType): number {
    return bp === 'sm' ? 620 : 900;
  }

  static detailMax(bp: BreakpointType): number {
    if (bp === 'sm') return 620;
    if (bp === 'md') return 860;
    if (bp === 'lg') return 980;
    return 1060;
  }

  /** 侧栏占用后，页面实际可用的内容宽度。 */
  static contentWidth(windowWidthVp: number, bp: BreakpointType, sidebarWidthVp: number): number {
    const usable = Math.max(280, windowWidthVp - sidebarWidthVp);
    return Math.max(280, Math.min(usable - Layout.gutter(bp) * 2, Layout.contentMax(bp)));
  }

  /** 断点决定底部输入胶囊的最大宽度，避免大屏上拉成一根长条。 */
  static composerMax(bp: BreakpointType): number {
    return bp === 'sm' ? 620 : 720;
  }
}
