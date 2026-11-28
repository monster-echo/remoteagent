import { describe, it, expect } from '@ohos/hypium';
import { buildCustomSteps, customHighRisk, findWorkflow, inferWorkflowId } from '../../../main/ets/common/WorkflowCatalog';
import { findEngine } from '../../../main/ets/common/ModelCatalog';
import { ModelEngineId, PairedDevice } from '../../../main/ets/common/Types';

export default function remoteAgentTest() {
  describe('RemoteAgentUnit', () => {
    it('findsWorkflow', 0, () => {
      const workflow = findWorkflow('clean');
      expect(workflow !== null).assertTrue();
      expect(workflow!.title.length > 0).assertTrue();
      expect(findWorkflow('missing')).assertNull();
    });

    it('infersWorkflowFromPrompt', 0, () => {
      expect(inferWorkflowId('请清理下载目录')).assertEqual('clean');
      expect(inferWorkflowId('汇总未读邮件')).assertEqual('mail');
      expect(inferWorkflowId('执行构建巡检')).assertEqual('build');
      expect(inferWorkflowId('帮我做一件完全自定义的事')).assertEqual('custom');
    });

    it('marksHighRiskPrompts', 0, () => {
      expect(customHighRisk('删除所有文件')).assertTrue();
      expect(customHighRisk('sudo reboot')).assertTrue();
      expect(customHighRisk('汇总未读邮件')).assertFalse();
    });

    it('resolvesModelEngines', 0, () => {
      expect(findEngine('deepseek').requiresKey).assertTrue();
      expect(findEngine('ollama').defaultBaseUrl.length > 0).assertTrue();
      expect(findEngine('missing' as ModelEngineId).id.length > 0).assertTrue();
    });
  });
}

export function remoteAgentIntegrationTest() {
  describe('RemoteAgentIntegration', () => {
    it('plansHighRiskTaskAndDeviceRoundtrip', 0, () => {
      const steps = buildCustomSteps('删除所有文件');
      expect(steps.length >= 3).assertTrue();
      expect(steps[2].riskLevel).assertEqual('L3_HIGH');
      const dev = PairedDevice.create('Mac Studio', 'macos', 'cloud_relay', 12, [], true);
      expect(dev.isOnline()).assertTrue();
      const snap = dev.toSnapshot();
      const restored = PairedDevice.fromSnapshot(snap);
      expect(restored.publicKeyFingerprint).assertEqual(dev.publicKeyFingerprint);
    });
  });
}
