import { common } from '@kit.AbilityKit';
import { Want, WantAgent, wantAgent } from '@kit.AbilityKit';
import { liveViewManager } from '@kit.LiveViewKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { TaskStatus } from '../common/Types';

const TAG = 'RemoteLiveView';

export interface LiveViewState {
  taskId: string;
  title: string;
  status: TaskStatus;
  progress: number;
  stepTitle: string;
  deviceName: string;
}

/**
 * 系统实况窗（Live View Kit）适配。
 *
 * 实况窗权益需要在 AGC 申请，未获权益/系统关闭开关/模拟器上 start 会失败；
 * 所有失败都收敛为 unavailable=true，App 内的实时胶囊仍然照常展示，
 * 保证「功能有降级、体验不掉线」。
 */
export class LiveViewService {
  private static started: boolean = false;
  private static unavailable: boolean = false;
  private static sequence: number = 1;
  private static currentId: number = 0;
  private static agent: WantAgent | null = null;
  private static agentTaskId: string = '';
  private static lastView: liveViewManager.LiveView | null = null;

  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.LiveView.LiveViewService');
    } catch (_e) {
      return false;
    }
  }

  private static numericId(taskId: string): number {
    let h = 0;
    for (let i = 0; i < taskId.length; i++) {
      h = (Math.imul(h, 31) + taskId.charCodeAt(i)) | 0;
    }
    return Math.abs(h % 2147483000) + 1;
  }

  private static async buildAgent(taskId: string): Promise<WantAgent | null> {
    if (LiveViewService.agent !== null && LiveViewService.agentTaskId === taskId) {
      return LiveViewService.agent;
    }
    try {
      const want: Want = {
        bundleName: 'tech.zhongbei.remoteagent',
        abilityName: 'EntryAbility',
        parameters: {
          'menuCode': 'liveview',
          'taskId': taskId
        }
      };
      const info: wantAgent.WantAgentInfo = {
        wants: [want],
        actionType: wantAgent.OperationType.START_ABILITIES,
        requestCode: 1,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent = await wantAgent.getWantAgent(info);
      LiveViewService.agent = agent;
      LiveViewService.agentTaskId = taskId;
      return agent;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'build wantAgent failed: %{public}s', JSON.stringify(e));
      return null;
    }
  }

  private static buildView(state: LiveViewState, agent: WantAgent): liveViewManager.LiveView {
    const waiting = state.status === 'awaiting_risk_approval';
    const done = state.status === 'completed';
    const stopped = state.status === 'stopped' || state.status === 'failed';
    const title = waiting ? `待审批 · ${state.title}` :
      (done ? `已完成 · ${state.title}` : (stopped ? `已中断 · ${state.title}` : state.title));
    const contentText = waiting ? `请确认：${state.stepTitle}` :
      (done ? '任务已完成，点击查看产物' : (stopped ? '任务已终止，已保留审计日志' : `正在执行：${state.stepTitle}`));
    const safeProgress = Math.max(0, Math.min(100, state.progress));
    const rich: liveViewManager.RichText[] = [
      { text: contentText },
      { text: ` · ${safeProgress}%` }
    ];
    const extension: liveViewManager.ExtensionData = {
      text: state.deviceName,
      type: liveViewManager.ExtensionType.EXTENSION_TYPE_COMMON_TEXT
    };
    const layout: liveViewManager.ProgressLayout = {
      layoutType: liveViewManager.LayoutType.LAYOUT_TYPE_PROGRESS,
      progress: safeProgress,
      color: '#FF18181B',
      backgroundColor: '#19000000',
      indicatorType: liveViewManager.IndicatorType.INDICATOR_TYPE_UNDISPLAYED,
      lineType: liveViewManager.LineType.LINE_TYPE_NORMAL_SOLID_LINE
    };
    const capsule: liveViewManager.ProgressCapsule = {
      type: liveViewManager.CapsuleType.CAPSULE_TYPE_PROGRESS,
      status: 1,
      icon: 'liveview/icon.png',
      backgroundColor: waiting ? '#FFF59E0B' : '#FF18181B',
      max: 100,
      progress: safeProgress,
      indeterminate: true
    };
    const primary: liveViewManager.PrimaryData = {
      title: title,
      content: rich,
      keepTime: 10,
      clickAction: agent,
      extensionData: extension,
      layoutData: layout
    };
    const data: liveViewManager.LiveViewData = {
      primary: primary,
      capsule: capsule
    };
    const view: liveViewManager.LiveView = {
      id: LiveViewService.numericId(state.taskId),
      event: 'TIMER',
      sequence: LiveViewService.sequence,
      isMute: !waiting,
      liveViewData: data
    };
    return view;
  }

  static async sync(enabled: boolean, state: LiveViewState): Promise<void> {
    if (!enabled || !LiveViewService.isSupported() || LiveViewService.unavailable) {
      return;
    }
    const ending = state.status === 'completed' || state.status === 'stopped' || state.status === 'failed';
    try {
      const agent = await LiveViewService.buildAgent(state.taskId);
      if (agent === null) return;
      const id = LiveViewService.numericId(state.taskId);
      if (LiveViewService.started && LiveViewService.currentId !== id) {
        // 上一单没正常结束就换了任务：先真正 stop 旧窗，再重建
        if (LiveViewService.lastView !== null) {
          try {
            LiveViewService.sequence += 1;
            LiveViewService.lastView.sequence = LiveViewService.sequence;
            await liveViewManager.stopLiveView(LiveViewService.lastView);
          } catch (_e) {
            // 系统已回收旧窗时忽略
          }
        }
        LiveViewService.lastView = null;
        LiveViewService.started = false;
        LiveViewService.sequence = 1;
      }
      LiveViewService.sequence += 1;
      const view = LiveViewService.buildView(state, agent);
      if (ending) {
        if (!LiveViewService.started) return;
        LiveViewService.started = false;
        try {
          await liveViewManager.stopLiveView(view);
        } catch (_e) {
          // 已经结束/从未创建成功都算成功收尾
        }
        LiveViewService.lastView = null;
        LiveViewService.currentId = 0;
        LiveViewService.sequence = 1;
        return;
      }
      LiveViewService.lastView = view;
      if (!LiveViewService.started) {
        LiveViewService.currentId = id;
        await liveViewManager.startLiveView(view);
        LiveViewService.started = true;
      } else {
        await liveViewManager.updateLiveView(view);
      }
    } catch (e) {
      const err = e as BusinessError;
      // 1003500005：无实况窗权益；1003500004：用户关闭了实况窗。降级为 App 内胶囊。
      hilog.info(0x0001, TAG, 'live view unavailable code=%{public}d message=%{public}s',
        err.code === undefined ? -1 : err.code, err.message === undefined ? '' : err.message);
      LiveViewService.unavailable = true;
      LiveViewService.started = false;
    }
  }

  static async stopAll(): Promise<void> {
    if (LiveViewService.started && LiveViewService.lastView !== null) {
      try {
        LiveViewService.sequence += 1;
        LiveViewService.lastView.sequence = LiveViewService.sequence;
        await liveViewManager.stopLiveView(LiveViewService.lastView);
      } catch (_e) {
        // 用户关闭实况窗或系统已回收时忽略
      }
    }
    LiveViewService.started = false;
    LiveViewService.unavailable = false;
    LiveViewService.sequence = 1;
    LiveViewService.currentId = 0;
    LiveViewService.agent = null;
    LiveViewService.agentTaskId = '';
    LiveViewService.lastView = null;
  }
}
