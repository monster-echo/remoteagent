/** 时间、字节、状态等纯展示格式化，页面里不再各写一份。 */
export class Formatters {
  static two(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }

  /** 秒 → 00:04 */
  static clock(sec: number): string {
    const s = Math.max(0, Math.round(sec));
    const m = Math.floor(s / 60);
    return `${Formatters.two(m)}:${Formatters.two(s % 60)}`;
  }

  /** 毫秒 → 1.2s / 2m 03s */
  static durationMs(ms: number): string {
    if (ms < 1000) return `${Math.max(0, Math.round(ms))}ms`;
    const sec = ms / 1000;
    if (sec < 60) return `${sec.toFixed(1)}s`;
    let total = Math.round(sec);
    const rem = total % 60;
    const mins = Math.floor(total / 60);
    return `${mins}m ${Formatters.two(rem)}s`;
  }

  static bytes(n: number): string {
    if (n <= 0) return '0 B';
    if (n < 1024) return `${n} B`;
    if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
    if (n < 1024 * 1024 * 1024) return `${(n / 1024 / 1024).toFixed(1)} MB`;
    return `${(n / 1024 / 1024 / 1024).toFixed(2)} GB`;
  }

  /** 14:32 */
  static hhmm(ms: number): string {
    const d = new Date(ms);
    return `${Formatters.two(d.getHours())}:${Formatters.two(d.getMinutes())}`;
  }

  /** 11-28 14:32 */
  static dateTime(ms: number): string {
    const d = new Date(ms);
    return `${Formatters.two(d.getMonth() + 1)}-${Formatters.two(d.getDate())} ${Formatters.two(d.getHours())}:${Formatters.two(d.getMinutes())}`;
  }

  /** 2026-11-28 */
  static dateKey(ms: number): string {
    const d = new Date(ms);
    return `${d.getFullYear()}-${Formatters.two(d.getMonth() + 1)}-${Formatters.two(d.getDate())}`;
  }

  static relative(ms: number): string {
    const diff = Date.now() - ms;
    if (diff < 60 * 1000) return '刚刚';
    if (diff < 60 * 60 * 1000) return `${Math.floor(diff / 60000)} 分钟前`;
    if (diff < 24 * 60 * 60 * 1000) return `${Math.floor(diff / 3600000)} 小时前`;
    if (diff < 7 * 24 * 60 * 60 * 1000) return `${Math.floor(diff / 86400000)} 天前`;
    return Formatters.dateTime(ms);
  }

  static shortHash(hash: string): string {
    if (!hash) return '—';
    if (hash.length <= 16) return hash;
    return `${hash.substring(0, 8)}…${hash.substring(hash.length - 6)}`;
  }

  static fingerprint(fp: string): string {
    if (!fp) return '—';
    const groups: string[] = [];
    for (let i = 0; i < fp.length && i < 32; i += 4) {
      groups.push(fp.substring(i, i + 4));
    }
    return groups.join(' ');
  }

  static truncate(text: string, max: number): string {
    if (text.length <= max) return text;
    return `${text.substring(0, Math.max(0, max - 1))}…`;
  }

  static percent(n: number): string {
    return `${Math.max(0, Math.min(100, Math.round(n)))}%`;
  }

  static rtt(ms: number): string {
    return ms > 0 ? `${ms}ms` : '—';
  }
}
