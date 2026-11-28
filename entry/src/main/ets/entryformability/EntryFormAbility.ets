import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WidgetPublisher } from '../services/WidgetPublisher';

const TAG = 'RemoteFormAbility';

/**
 * 「随手派 · 一键派活」服务卡片的数据提供方。
 *
 * 卡片跑在独立进程，只读主进程写好的 Preferences 快照，绝不初始化数据库或网络；
 * 任何一次 onAddForm 卡住都会让桌面留白，所以这里全部是同步读 + 立即返回。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const snap = WidgetPublisher.readSnapshot(this.context);
    return WidgetPublisher.toBinding(snap);
  }

  onUpdateForm(formId: string): void {
    const snap = WidgetPublisher.readSnapshot(this.context);
    formProvider.updateForm(formId, WidgetPublisher.toBinding(snap)).catch((e: Error) => {
      hilog.warn(0x0001, TAG, 'updateForm failed: %{public}s', e.message);
    });
  }

  onFormEvent(formId: string, message: string): void {
    if (message === 'refresh') {
      this.onUpdateForm(formId);
    }
  }

  onRemoveForm(formId: string): void {
    hilog.info(0x0001, TAG, 'form removed: %{public}s', formId);
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }
}
