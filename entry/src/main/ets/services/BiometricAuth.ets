import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { userAuth } from '@kit.UserAuthenticationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CryptoVault } from './CryptoVault';

const TAG = 'RemoteBioAuth';
const SUCCESS_CODE = 12500000;

/**
 * 高危操作二次审批的生物认证封装。
 *
 * 真实流程：User Authentication Kit 弹系统认证控件 → 成功后主控端签发一次性
 * Ed25519 审批凭证（绑定 taskId + stepId + commandHash + 3 分钟 TTL）。
 * 本类只负责“是不是本人”，凭证签发在 AgentEngine 内完成。
 */
export class BiometricAuth {
  static isSupported(): boolean {
    try {
      return canIUse('SystemCapability.UserIAM.UserAuth.Core');
    } catch (_e) {
      return false;
    }
  }

  static async ensurePermission(context: common.UIAbilityContext): Promise<boolean> {
    const permission: Permissions = 'ohos.permission.ACCESS_BIOMETRIC';
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const tokenId: number = context.applicationInfo.accessTokenId;
      const status = await atManager.checkAccessToken(tokenId, permission);
      if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) return true;
      const permissions: Permissions[] = [permission];
      const result = await atManager.requestPermissionsFromUser(context, permissions);
      return result.authResults.length > 0 && result.authResults[0] === 0;
    } catch (e) {
      hilog.warn(0x0001, TAG, 'permission request failed: %{public}s', JSON.stringify(e));
      return false;
    }
  }

  /**
   * 拉起指纹 / 人脸认证。返回 true 才能签发审批凭证；任何异常、取消、超时都是 false。
   * 系统没有录入生物特征时会自动退到锁屏密码（PIN），符合 Fail-Safe 原则。
   */
  static async authenticate(context: common.UIAbilityContext, title: string): Promise<boolean> {
    if (!BiometricAuth.isSupported()) return false;
    const granted = await BiometricAuth.ensurePermission(context);
    if (!granted) return false;

    return new Promise<boolean>((resolve) => {
      let settled = false;
      const finish = (ok: boolean): void => {
        if (settled) return;
        settled = true;
        resolve(ok);
      };
      try {
        const challenge = CryptoVault.randomBytes(16);
        const authParam: userAuth.AuthParam = {
          challenge: challenge,
          authType: [userAuth.UserAuthType.FACE, userAuth.UserAuthType.FINGERPRINT, userAuth.UserAuthType.PIN],
          authTrustLevel: userAuth.AuthTrustLevel.ATL3
        };
        const widgetParam: userAuth.WidgetParam = {
          title: title
        };
        const instance = userAuth.getUserAuthInstance(authParam, widgetParam);
        instance.on('result', {
          onResult: (result: userAuth.UserAuthResult) => {
            const ok = result.result === SUCCESS_CODE;
            hilog.info(0x0001, TAG, 'auth result=%{public}d', result.result);
            finish(ok);
          }
        });
        instance.start();
        // 系统认证控件最长 60s；超时按拒绝处理，避免审批弹窗永远转圈
        setTimeout(() => finish(false), 60000);
      } catch (e) {
        const err = e as BusinessError;
        hilog.warn(0x0001, TAG, 'auth failed code=%{public}d message=%{public}s', err.code, err.message);
        finish(false);
      }
    });
  }
}
