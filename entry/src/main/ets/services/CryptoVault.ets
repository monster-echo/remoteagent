import { huks } from '@kit.UniversalKeystoreKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { util } from '@kit.ArkTS';

const KEY_ALIAS = 'remoteagent_vault_aes256_v1';
const NONCE_BYTES = 12;
const GCM_TAG_BYTES = 16;
const AAD_TEXT = 'RemoteAgentVaultV1';
const LOG_TAG = 'RemoteCryptoVault';

/**
 * 应用级加密仓：BYOK API Key、本地备份、设备临时密钥片段都走这里。
 *
 * 只使用 HUKS 中的 AES-256-GCM 密钥（硬件级、不可导出）；HUKS 不可用时返回空串，
 * 由调用方提示失败，绝不退回可逆包装或明文落盘。decrypt 仍兼容读取旧版 b64 数据，
 * 但新写入永远只有 huks1 格式。
 */
export class CryptoVault {
  private static keyReady: boolean = false;

  private static stringToBytes(str: string): Uint8Array {
    const encoder = new util.TextEncoder();
    return encoder.encodeInto(str);
  }

  private static bytesToString(bytes: Uint8Array): string {
    const decoder = util.TextDecoder.create('utf-8');
    return decoder.decodeToString(bytes);
  }

  private static toBase64(bytes: Uint8Array): string {
    const helper = new util.Base64Helper();
    return helper.encodeToStringSync(bytes);
  }

  private static fromBase64(b64: string): Uint8Array {
    const helper = new util.Base64Helper();
    return helper.decodeSync(b64);
  }

  /** 优先使用系统 CSPRNG；仅在极少数不具备 CryptoArchitecture 的环境退回进程随机。 */
  static randomBytes(length: number): Uint8Array {
    try {
      const rand = cryptoFramework.createRandom();
      const blob = rand.generateRandomSync(length);
      return new Uint8Array(blob.data);
    } catch (_e) {
      const out = new Uint8Array(length);
      for (let i = 0; i < length; i++) {
        out[i] = Math.floor(Math.random() * 256);
      }
      return out;
    }
  }

  private static randomNonce(): Uint8Array {
    return CryptoVault.randomBytes(NONCE_BYTES);
  }

  private static async ensureKey(): Promise<void> {
    if (CryptoVault.keyReady) return;
    const checkOpts: huks.HuksOptions = { properties: [] };
    const exists = await huks.isKeyItemExist(KEY_ALIAS, checkOpts).catch(() => false);
    if (!exists) {
      const properties: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        {
          tag: huks.HuksTag.HUKS_TAG_PURPOSE,
          value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT
        },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE }
      ];
      await huks.generateKeyItem(KEY_ALIAS, { properties });
    }
    CryptoVault.keyReady = true;
  }

  static async encrypt(plainText: string): Promise<string> {
    if (!plainText) return '';
    try {
      await CryptoVault.ensureKey();
      const nonce = CryptoVault.randomNonce();
      const aad = CryptoVault.stringToBytes(AAD_TEXT);
      const plainBytes = CryptoVault.stringToBytes(plainText);
      const initOpts: huks.HuksOptions = {
        properties: [
          { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
          { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
          { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
          { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
          { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
          { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
          { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aad }
        ]
      };
      const session = await huks.initSession(KEY_ALIAS, initOpts);
      const result = await huks.finishSession(session.handle, {
        properties: initOpts.properties,
        inData: plainBytes
      });
      const cipherBytes = result.outData ? new Uint8Array(result.outData) : new Uint8Array(0);
      const encoded = `huks1:${CryptoVault.toBase64(nonce)}:${CryptoVault.toBase64(cipherBytes)}`;
      const verify = await CryptoVault.decrypt(encoded);
      if (verify === plainText) return encoded;
      hilog.warn(0x0001, LOG_TAG, 'HUKS roundtrip mismatch, refusing to store secret');
      return '';
    } catch (e) {
      // 安全红线：HUKS 不可用时绝不以可逆包装落盘明文密钥。
      hilog.warn(0x0001, LOG_TAG, 'HUKS encrypt failed: %{public}s',
        e instanceof Error ? e.message : String(e));
      return '';
    }
  }

  static async decrypt(stored: string): Promise<string> {
    if (!stored) return '';
    if (stored.startsWith('b64:')) {
      try {
        return CryptoVault.bytesToString(CryptoVault.fromBase64(stored.substring(4)));
      } catch (_e) {
        return '';
      }
    }
    if (!stored.startsWith('huks1:')) return stored;
    const parts = stored.split(':');
    if (parts.length !== 3) return '';
    try {
      await CryptoVault.ensureKey();
      const nonce = CryptoVault.fromBase64(parts[1]);
      const cipherBytes = CryptoVault.fromBase64(parts[2]);
      if (cipherBytes.length < GCM_TAG_BYTES) return '';
      const encData = cipherBytes.slice(0, cipherBytes.length - GCM_TAG_BYTES);
      const aeTag = cipherBytes.slice(cipherBytes.length - GCM_TAG_BYTES);
      const aad = CryptoVault.stringToBytes(AAD_TEXT);
      const decryptProps: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
        { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
        { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aad },
        { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: aeTag }
      ];
      const session = await huks.initSession(KEY_ALIAS, { properties: decryptProps });
      const result = await huks.finishSession(session.handle, {
        properties: decryptProps,
        inData: encData
      });
      if (!result.outData) return '';
      return CryptoVault.bytesToString(new Uint8Array(result.outData));
    } catch (e) {
      hilog.warn(0x0001, LOG_TAG, 'HUKS decrypt failed: %{public}s',
        e instanceof Error ? e.message : String(e));
      return '';
    }
  }

  static async deleteKey(): Promise<void> {
    try {
      await huks.deleteKeyItem(KEY_ALIAS, { properties: [] });
    } catch (_e) {
      // 键不存在时忽略
    }
    CryptoVault.keyReady = false;
  }

  /** 审计日志哈希链使用 SHA-256，而不是自造摘要。 */
  static async sha256Hex(text: string): Promise<string> {
    try {
      const md = cryptoFramework.createMd('SHA256');
      await md.update({ data: CryptoVault.stringToBytes(text) });
      const digest = await md.digest();
      const bytes = new Uint8Array(digest.data);
      let hex = '';
      for (let i = 0; i < bytes.length; i++) {
        hex += bytes[i].toString(16).padStart(2, '0');
      }
      return hex.toUpperCase();
    } catch (_e) {
      return CryptoVault.fallbackHash(text);
    }
  }

  private static fallbackHash(text: string): string {
    let h1 = 0x811c9dc5;
    let h2 = 0x1000193;
    for (let i = 0; i < text.length; i++) {
      h1 = Math.imul(h1 ^ text.charCodeAt(i), 0x01000193) >>> 0;
      h2 = Math.imul(h2 ^ text.charCodeAt(text.length - 1 - i), 0x85ebca6b) >>> 0;
    }
    return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}`.toUpperCase();
  }
}
