import { ModelEngineId, ModelEngineOption } from './Types';

/** 模型引擎目录：官方托管 / BYOK 三种入口。 */
export const MODEL_ENGINES: ModelEngineOption[] = [
  {
    id: 'official',
    name: '官方托管模型',
    subtitle: '免配置 · 每日免费 5 次 · Pro 无限',
    providerMode: 'official',
    defaultBaseUrl: '',
    defaultModelId: 'remoteagent-pro',
    requiresKey: false,
    keyHint: '无需 API Key，由官方高可用网关代理'
  },
  {
    id: 'deepseek',
    name: 'DeepSeek · BYOK',
    subtitle: '零差价直连 · 推荐极客与开发者',
    providerMode: 'byok',
    defaultBaseUrl: 'https://api.deepseek.com/v1',
    defaultModelId: 'deepseek-chat',
    requiresKey: true,
    keyHint: '填入 DeepSeek 平台创建的 API Key'
  },
  {
    id: 'openai',
    name: 'OpenAI 兼容 · BYOK',
    subtitle: '任意 OpenAI 兼容端点 / 自建网关',
    providerMode: 'byok',
    defaultBaseUrl: 'https://api.openai.com/v1',
    defaultModelId: 'gpt-4o-mini',
    requiresKey: true,
    keyHint: '支持 OpenAI 兼容的 /chat/completions 端点'
  },
  {
    id: 'ollama',
    name: 'Ollama · 本地端侧',
    subtitle: '完全离线 · 不出本机网络',
    providerMode: 'byok',
    defaultBaseUrl: 'http://127.0.0.1:11434/v1',
    defaultModelId: 'qwen2.5:7b',
    requiresKey: false,
    keyHint: '本地 Ollama 默认无需 Key，确保服务已启动'
  }
];

export function findEngine(id: ModelEngineId): ModelEngineOption {
  for (let i = 0; i < MODEL_ENGINES.length; i++) {
    if (MODEL_ENGINES[i].id === id) return MODEL_ENGINES[i];
  }
  return MODEL_ENGINES[1];
}
