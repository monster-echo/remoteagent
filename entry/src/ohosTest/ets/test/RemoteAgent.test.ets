import { describe, it, expect } from '@ohos/hypium';
import { buildCustomSteps, customHighRisk, findWorkflow, inferWorkflowId } from '../../../main/ets/common/WorkflowCatalog';
import { findEngine } from '../../../main/ets/common/ModelCatalog';
import { ModelEngineId, PairedDevice } from '../../../main/ets/common/Types';
import { PairingService } from '../../../main/ets/services/PairingService';
import { BridgeCrypto } from '../../../main/ets/services/BridgeCrypto';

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

    it('parsesRemoteAgentV2PairingLink', 0, () => {
      const key = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
      const link = `remoteagent://pair?v=2&relay=${encodeURIComponent('wss://relay.example/agent/v1')}` +
        `&deviceId=dev_test&code=123456&name=Test%20PC&platform=macos&key=${key}`;
      const parsed = PairingService.parse(link);
      expect(parsed.valid).assertTrue();
      expect(parsed.deviceId).assertEqual('dev_test');
      expect(parsed.pairCode).assertEqual('123456');
      expect(parsed.relayUrl).assertEqual('wss://relay.example/agent/v1');
      expect(parsed.pairKey).assertEqual(key);
    });

    it('rejectsIncompletePairingLink', 0, () => {
      expect(PairingService.parse('remoteagent://pair?v=2&deviceId=x&code=1').valid).assertFalse();
      expect(PairingService.parse('https://example.com').valid).assertFalse();
    });

    it('roundTripsBase64UrlKeys', 0, () => {
      const bytes = new Uint8Array(32);
      for (let i = 0; i < bytes.length; i++) bytes[i] = i + 1;
      const encoded = BridgeCrypto.toBase64Url(bytes);
      const decoded = BridgeCrypto.fromBase64Url(encoded);
      expect(decoded.length).assertEqual(32);
      expect(decoded[0]).assertEqual(1);
      expect(decoded[31]).assertEqual(32);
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
