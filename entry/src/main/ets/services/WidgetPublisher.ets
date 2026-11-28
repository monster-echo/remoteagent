import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { formBindingData, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppConstants } from '../common/Constants';
import { WidgetSnapshot } from '../common/Types';

/** 卡片数据的纯数据构造 + 推送；FormAbility 与主进程共用同一份快照结构。 */
export class WidgetPublisher {
  static emptySnapshot(): WidgetSnapshot {
    const snap: WidgetSnapshot = {
      deviceName: '未配对电脑',
      deviceStatus: '离线',
      taskTitle: '暂无进行中的任务',
      progress: 0,
      statusText: '待连接',
      quick1: '清理下载',
      quick2: '汇总邮件',
      quick3: '构建巡检',
      updatedAt: Date.now()
    };
    return snap;
  }

  static readSnapshot(context: common.Context): WidgetSnapshot {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context, { name: AppConstants.PREFS_NAME });
      const raw: string = prefs.getSync(AppConstants.WIDGET_KEY, '') as string;
      if (!raw) return WidgetPublisher.emptySnapshot();
      return JSON.parse(raw) as WidgetSnapshot;
    } catch (_e) {
      return WidgetPublisher.emptySnapshot();
    }
  }

  static async writeSnapshot(context: common.Context, snap: WidgetSnapshot): Promise<void> {
    try {
      const prefs: preferences.Preferences = preferences.getPreferencesSync(context, { name: AppConstants.PREFS_NAME });
      prefs.putSync(AppConstants.WIDGET_KEY, JSON.stringify(snap));
      await prefs.flush();
    } catch (_e) {
      // 卡片是增强项，失败不影响主流程
    }
  }

  static toBinding(snap: WidgetSnapshot): formBindingData.FormBindingData {
    return formBindingData.createFormBindingData(snap);
  }

  /** 把最新快照推给桌面已添加的卡片；没有卡片时静默返回。 */
  static async push(context: common.Context, snap: WidgetSnapshot): Promise<void> {
    await WidgetPublisher.writeSnapshot(context, snap);
    try {
      const forms = await formProvider.getPublishedRunningFormInfos();
      if (!forms || forms.length === 0) return;
      const binding = WidgetPublisher.toBinding(snap);
      for (let i = 0; i < forms.length; i++) {
        try {
          await formProvider.updateForm(forms[i].formId, binding);
        } catch (e) {
          hilog.warn(0x0001, 'RemoteWidget', 'update form failed: %{public}s', JSON.stringify(e));
        }
      }
    } catch (_e) {
      // 无卡片或系统不允许时静默
    }
  }
}
