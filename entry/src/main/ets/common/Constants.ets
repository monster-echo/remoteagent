export type BreakpointType = 'sm' | 'md' | 'lg' | 'xl';

export class AppConstants {
  static readonly BUNDLE_NAME: string = 'tech.zhongbei.remoteagent';
  static readonly APP_NAME: string = '随手派';
  static readonly APP_NAME_EN: string = 'RemoteAgent';
  static readonly VERSION_NAME: string = '1.0.0';
  static readonly VERSION_CODE: number = 1000000;
  static readonly ICP_LABEL: string = 'Version 1.0.0 · 粤ICP备2026058800号-1A';
  static readonly SUPPORT_EMAIL: string = 'hello@zhongbei.tech';

  static readonly PREFS_NAME: string = 'remoteagent_prefs';
  static readonly DB_NAME: string = 'remoteagent.db';
  static readonly SETTINGS_KEY: string = 'settings_json';
  static readonly MCP_KEY: string = 'mcp_json';
  static readonly WIDGET_KEY: string = 'widget_snapshot';
  static readonly PENDING_WIDGET_KEY: string = 'pending_widget_dispatch';

  /** 免费版 1 台、Pro 最多 5 台受控电脑 */
  static readonly FREE_DEVICE_LIMIT: number = 1;
  static readonly PRO_DEVICE_LIMIT: number = 5;
  /** 免费版官方模型每日 5 次，BYOK 不限次 */
  static readonly FREE_DAILY_TASKS: number = 5;
  /** 高危审批有效期（秒）：超时 Fail-Safe 自动拒绝并跳过 */
  static readonly APPROVAL_TTL_SEC: number = 180;
  static readonly MAX_HISTORY: number = 100;
  static readonly MAX_AUDIT: number = 500;

  static readonly IAP_PRO_MONTHLY: string = 'remoteagent_pro_monthly';
  static readonly IAP_PRO_YEARLY: string = 'remoteagent_pro_yearly';

  static readonly MODEL_OFFICIAL_NAME: string = '官方托管模型';
  static readonly MODEL_DEEPSEEK_NAME: string = 'DeepSeek · BYOK';
  static readonly MODEL_OPENAI_NAME: string = 'OpenAI 兼容 · BYOK';
  static readonly MODEL_OLLAMA_NAME: string = 'Ollama · 本地端侧';

  static readonly E2EE_CIPHER: string = 'AES-256-GCM';
  static readonly E2EE_SIGN_ALG: string = 'Ed25519 (HUKS)';
  static readonly E2EE_KEX: string = 'X25519 · HKDF-SHA256';

  static readonly PLACEHOLDER_HOME: string = '~/Downloads';
}

/** 风险标签对应的语义色资源名（页面里用 $r 映射，不在这里拼资源）。 */
export class ColorTokens {
  static readonly ONLINE: string = 'online';
  static readonly WARNING: string = 'warning';
  static readonly DANGER: string = 'danger';
}
