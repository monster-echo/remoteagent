import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

export interface EncryptedFrame {
  t: string;
  v: number;
  iv: string;
  data: string;
}

const TRANSFORM: string = 'AES256|GCM|PKCS7';
const TAG_BYTES: number = 16;
const IV_BYTES: number = 12;

/**
 * AES-256-GCM transport layer for the relay frames.
 *
 * The key is the random pairing secret embedded in the QR pair URL and stored
 * only on the phone and PC. The relay sees `{t:'enc',iv,data}` only. The key is
 * never sent to the relay.
 */
export class BridgeCrypto {
  private key: cryptoFramework.SymKey;
  private encoder: util.TextEncoder = new util.TextEncoder();
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private b64: util.Base64Helper = new util.Base64Helper();

  private constructor(key: cryptoFramework.SymKey) {
    this.key = key;
  }

  static async create(secret: string): Promise<BridgeCrypto | null> {
    if (secret.length === 0) return null;
    try {
      const bytes = BridgeCrypto.fromBase64Url(secret);
      if (bytes.length !== 32) return null;
      const generator = cryptoFramework.createSymKeyGenerator('AES256');
      const key = await generator.convertKey({ data: bytes });
      return new BridgeCrypto(key);
    } catch (_e) {
      return null;
    }
  }

  async encrypt(value: Object): Promise<EncryptedFrame | null> {
    try {
      const iv = BridgeCrypto.randomBytes(IV_BYTES);
      const cipher = cryptoFramework.createCipher(TRANSFORM);
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: iv },
        aad: { data: new Uint8Array(0) },
        authTag: { data: new Uint8Array(TAG_BYTES) }
      };
      await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, this.key, params);
      const plain = this.encoder.encodeInto(JSON.stringify(value));
      const output = await cipher.doFinal({ data: plain });
      if (!output || !output.data || output.data.length <= TAG_BYTES) return null;
      return {
        t: 'enc',
        v: 2,
        iv: BridgeCrypto.toBase64Url(iv),
        data: BridgeCrypto.toBase64Url(new Uint8Array(output.data))
      };
    } catch (_e) {
      return null;
    }
  }

  async decrypt(frame: EncryptedFrame): Promise<Object | null> {
    try {
      if (frame.t !== 'enc' || frame.v !== 2) return null;
      const iv = BridgeCrypto.fromBase64Url(frame.iv);
      const packed = BridgeCrypto.fromBase64Url(frame.data);
      if (iv.length !== IV_BYTES || packed.length <= TAG_BYTES) return null;
      const tag = packed.slice(packed.length - TAG_BYTES);
      const cipherText = packed.slice(0, packed.length - TAG_BYTES);
      const cipher = cryptoFramework.createCipher(TRANSFORM);
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: iv },
        aad: { data: new Uint8Array(0) },
        authTag: { data: tag }
      };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, this.key, params);
      const output = await cipher.doFinal({ data: cipherText });
      if (!output || !output.data || output.data.length === 0) return null;
      const text = this.decoder.decodeToString(new Uint8Array(output.data));
      return JSON.parse(text) as Object;
    } catch (_e) {
      return null;
    }
  }

  static randomBytes(length: number): Uint8Array {
    const blob = cryptoFramework.createRandom().generateRandomSync(length);
    return new Uint8Array(blob.data);
  }

  static toBase64Url(bytes: Uint8Array): string {
    const raw = new util.Base64Helper().encodeToStringSync(bytes);
    let out = '';
    for (let i = 0; i < raw.length; i++) {
      const ch = raw.charAt(i);
      if (ch === '+') out += '-';
      else if (ch === '/') out += '_';
      else if (ch !== '=') out += ch;
    }
    return out;
  }

  static fromBase64Url(value: string): Uint8Array {
    let raw = '';
    for (let i = 0; i < value.length; i++) {
      const ch = value.charAt(i);
      if (ch === '-') raw += '+';
      else if (ch === '_') raw += '/';
      else raw += ch;
    }
    const pad = raw.length % 4;
    if (pad === 2) raw += '==';
    else if (pad === 3) raw += '=';
    return new util.Base64Helper().decodeSync(raw);
  }
}
