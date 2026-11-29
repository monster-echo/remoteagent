import { DevicePlatform, PairedDevice, SandboxDirectory } from '../common/Types';

export interface ParsedPairing {
  valid: boolean;
  message: string;
  deviceId: string;
  deviceName: string;
  platform: DevicePlatform;
  publicKeyFingerprint: string;
  lanHint: string;
  sas: string;
  expiresAt: number;
  relayUrl: string;
  pairCode: string;
  pairKey: string;
}

function invalid(message: string): ParsedPairing {
  return {
    valid: false,
    message: message,
    deviceId: '',
    deviceName: '',
    platform: 'macos',
    publicKeyFingerprint: '',
    lanHint: '',
    sas: '',
    expiresAt: 0,
    relayUrl: '',
    pairCode: '',
    pairKey: ''
  };
}

function platformOf(raw: string): DevicePlatform {
  const v = raw.toLowerCase();
  if (v.includes('harmony') || v.includes('ohos')) return 'harmony_pc';
  if (v.includes('win')) return 'windows';
  if (v.includes('linux')) return 'linux';
  return 'macos';
}

/**
 * RemoteAgent v2 pairing link.
 *
 * remoteagent://pair?v=2&relay=wss%3A%2F%2F...%2Fagent%2Fv1
 *   &deviceId=dev_...&code=123456&name=Mac%20Studio&platform=macos&key=<base64url>
 *
 * `key` is the 32-byte end-to-end encryption secret. It is generated on the PC
 * and never sent to the relay; the phone stores it via HUKS after pairing.
 */
export class PairingService {
  static parse(raw: string): ParsedPairing {
    const text = (raw || '').trim();
    if (!text) return invalid('配对内容为空');
    if (!text.startsWith('remoteagent://pair')) {
      return invalid('不是随手派的配对链接');
    }
    try {
      return PairingService.parseUri(text);
    } catch (_e) {
      return invalid('配对链接编码损坏，请重新扫码');
    }
  }

  private static parseUri(text: string): ParsedPairing {
    const q = text.indexOf('?');
    if (q < 0) return invalid('配对链接缺少参数');
    const query = text.substring(q + 1);
    const parts = query.split('&');
    let id = '';
    let name = '';
    let code = '';
    let key = '';
    let os = '';
    let relay = '';
    let version = '';
    for (let i = 0; i < parts.length; i++) {
      const eq = parts[i].indexOf('=');
      if (eq < 0) continue;
      const field = parts[i].substring(0, eq);
      let value = '';
      try {
        value = decodeURIComponent(parts[i].substring(eq + 1));
      } catch (_e) {
        return invalid('配对链接包含非法转义字符');
      }
      if (field === 'deviceId' || field === 'id') id = value;
      else if (field === 'name') name = value;
      else if (field === 'code' || field === 'sas') code = value;
      else if (field === 'key') key = value;
      else if (field === 'platform' || field === 'os') os = value;
      else if (field === 'relay') relay = value;
      else if (field === 'v') version = value;
    }
    if (version.length > 0 && version !== '2') return invalid('配对链接版本过旧，请升级电脑端');
    if (id.length === 0 || name.length === 0) return invalid('配对链接字段不完整');
    if (code.length !== 6 || Number.isNaN(Number(code))) return invalid('配对码应为 6 位数字');
    if (key.length < 40) return invalid('配对链接缺少端到端密钥，请重新生成');
    if (!relay.startsWith('wss://') && !relay.startsWith('ws://')) {
      return invalid('中继地址无效');
    }
    return {
      valid: true,
      message: '配对链接校验通过',
      deviceId: id,
      deviceName: name,
      platform: platformOf(os),
      publicKeyFingerprint: PairedDevice.fingerprint(id),
      lanHint: '',
      sas: code,
      expiresAt: 0,
      relayUrl: relay,
      pairCode: code,
      pairKey: key
    };
  }

  static sasDisplay(sas: string): string {
    if (sas.length !== 6) return sas;
    return `${sas.substring(0, 3)} · ${sas.substring(3)}`;
  }

  static defaultDirs(platform: DevicePlatform): SandboxDirectory[] {
    if (platform === 'windows') return [{ path: 'C:\\Users', permission: 'read_only' }];
    if (platform === 'harmony_pc') return [{ path: '~/Workspace', permission: 'read_write' }];
    if (platform === 'linux') return [{ path: '~/workspace', permission: 'read_write' }];
    return [{ path: '~/Workspace', permission: 'read_write' }];
  }
}
