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
}

function invalid(message: string): ParsedPairing {
  const r: ParsedPairing = {
    valid: false,
    message: message,
    deviceId: '',
    deviceName: '',
    platform: 'macos',
    publicKeyFingerprint: '',
    lanHint: '',
    sas: '',
    expiresAt: 0
  };
  return r;
}

function platformOf(raw: string): DevicePlatform {
  const v = raw.toLowerCase();
  if (v.includes('harmony') || v.includes('ohos')) return 'harmony_pc';
  if (v.includes('win')) return 'windows';
  return 'macos';
}

function randomSas(): string {
  const n = Math.floor(100000 + Math.random() * 899999);
  return `${n}`;
}

/**
 * 电脑端二维码载荷解析。
 *
 * 二维码由电脑守护进程生成（120 秒有效）：
 * {"v":1,"id":"...","name":"Mac Studio","pk":"...","sas":"849206","lan":"192.168.1.8","os":"macos","exp":1730000000000}
 * 也兼容 remoteagent://pair?name=...&id=...&pk=...&sas=... 的 URI 形态。
 * 手机端只信任校验通过的载荷，SAS 必须由用户双端目视确认。
 */
export class PairingService {
  static parse(raw: string): ParsedPairing {
    const text = raw.trim();
    if (!text) return invalid('二维码内容为空');
    if (text.startsWith('remoteagent://pair')) {
      try {
        return PairingService.parseUri(text);
      } catch (_e) {
        return invalid('配对链接编码损坏，请重新扫码');
      }
    }
    if (!text.startsWith('{')) {
      return invalid('不是随手派的配对二维码');
    }
    try {
      const obj = JSON.parse(text) as Record<string, Object>;
      const id = PairingService.strField(obj, 'id');
      const name = PairingService.strField(obj, 'name');
      const pk = PairingService.strField(obj, 'pk');
      const sas = PairingService.strField(obj, 'sas');
      const lan = PairingService.strField(obj, 'lan');
      const os = PairingService.strField(obj, 'os');
      const expValue = obj['exp'];
      const exp = typeof expValue === 'number' ? expValue as number : 0;
      if (!id || !name || !sas) return invalid('配对码字段不完整');
      if (sas.length !== 6 || Number.isNaN(Number(sas))) return invalid('双端安全码格式不正确');
      if (exp > 0 && Date.now() > exp) return invalid('配对码已过期，请在电脑端重新生成');
      const result: ParsedPairing = {
        valid: true,
        message: '配对码校验通过',
        deviceId: id,
        deviceName: name,
        platform: platformOf(os),
        publicKeyFingerprint: pk ? PairedDevice.fingerprint(pk) : PairedDevice.fingerprint(id),
        lanHint: lan,
        sas: sas,
        expiresAt: exp
      };
      return result;
    } catch (_e) {
      return invalid('二维码内容无法解析');
    }
  }

  private static parseUri(text: string): ParsedPairing {
    const q = text.indexOf('?');
    if (q < 0) return invalid('配对链接缺少参数');
    const query = text.substring(q + 1);
    const parts = query.split('&');
    let id = '';
    let name = '';
    let pk = '';
    let sas = '';
    let lan = '';
    let os = '';
    for (let i = 0; i < parts.length; i++) {
      const eq = parts[i].indexOf('=');
      if (eq < 0) continue;
      const key = parts[i].substring(0, eq);
      let value = '';
      try {
        value = decodeURIComponent(parts[i].substring(eq + 1));
      } catch (_e) {
        return invalid('配对链接包含非法转义字符');
      }
      if (key === 'id') id = value;
      else if (key === 'name') name = value;
      else if (key === 'pk') pk = value;
      else if (key === 'sas') sas = value;
      else if (key === 'lan') lan = value;
      else if (key === 'os') os = value;
    }
    if (!id || !name || !sas) return invalid('配对链接字段不完整');
    if (sas.length !== 6 || Number.isNaN(Number(sas))) return invalid('双端安全码格式不正确');
    const result: ParsedPairing = {
      valid: true,
      message: '配对码校验通过',
      deviceId: id,
      deviceName: name,
      platform: platformOf(os),
      publicKeyFingerprint: pk ? PairedDevice.fingerprint(pk) : PairedDevice.fingerprint(id),
      lanHint: lan,
      sas: sas,
      expiresAt: 0
    };
    return result;
  }

  private static strField(obj: Record<string, Object>, key: string): string {
    const v = obj[key];
    return typeof v === 'string' ? v as string : '';
  }

  static sasDisplay(sas: string): string {
    if (sas.length !== 6) return sas;
    return `${sas.substring(0, 3)} · ${sas.substring(3)}`;
  }

  /** 模拟器 / 未部署守护进程时用于走通配对流程的演示载荷。 */
  static demoPayload(): string {
    const sas = randomSas();
    const payload = `{"v":1,"id":"dev_demo_${Date.now().toString(36)}","name":"鸿蒙电脑 MateBook",` +
      `"pk":"demo_${PairedDevice.randomHex(16)}","sas":"${sas}","lan":"192.168.1.8",` +
      `"os":"harmony_pc","exp":${Date.now() + 120000}}`;
    return payload;
  }

  static defaultDirs(platform: DevicePlatform): SandboxDirectory[] {
    if (platform === 'windows') {
      return [{ path: 'D:\\Workspace', permission: 'read_write' }];
    }
    if (platform === 'harmony_pc') {
      return [{ path: '~/Workspace', permission: 'read_write' }];
    }
    return [
      { path: '~/Downloads', permission: 'read_write' },
      { path: '~/Work', permission: 'read_write' }
    ];
  }
}
