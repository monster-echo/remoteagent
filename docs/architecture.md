# RemoteAgent 架构（DSH 产品版）

## 1. 组成

```text
HarmonyOS 手机端 (ArkUI V2)
  AppStore / BridgeClient / BridgeCrypto / HUKS
        │  WSS + AES-256-GCM
        ▼
RemoteAgent Relay (server/relay)
  配对、设备令牌、密文帧转发
        ▲
        │  WSS + AES-256-GCM
        ▼
DeepSeek Harness Host 插件 (@zhongbei/dsh-remoteagent)
  Workspace / Session / Tools / Approval / Schedule
        │
        ▼
DeepSeek Harness 运行时与工作区文件
```

手机不是 Agent 运行时；它只负责输入、展示、审批与连接状态。真正的执行发生在电脑端 DSH。

## 2. 关键映射

| DSH | 手机 |
| --- | --- |
| Workspace | 工作区列表；当前工作区 |
| Session | 会话 / 当前任务 |
| `tool/call` / `tool/result` | 步骤流 |
| `approval/request` | 安全审批 Sheet |
| `turn/end` | 任务完成 / 中断 / 失败 |
| Schedule task | 自动化 |
| Agent preset / model | 电脑端 DSH 管理，手机只展示 |

## 3. 一次派活的数据流

1. 手机选择工作区，输入任务。
2. `AppStore.dispatchPrompt` 生成本地 sessionId，创建 `RemoteTask`，立即显示 8%。
3. `BridgeClient.sendSessionCreate` 用配对密钥加密后经 relay 发给插件。
4. 插件调用 `ctx.sessionController.create({ workspaceId, sessionId })`。
   - DSH 应用 **standard agent preset**（真实文件/终端/搜索工具）和默认模型。
   - 若 DSH 规范化了 sessionId，插件在 `session.created` 中回传 `clientSessionId`；手机重映射任务 ID。
5. 插件调用 `sessionController.prompt({...}, signal)`；DSH 开始 turn。
6. 插件监听 `session/event`，把 `turn/start`、`tool/call`、`tool/result`、`assistant/message`、`turn/end` 加密发给手机。
7. 手机更新 `RemoteTask.steps/logs/status`，同步实况窗、服务卡片与审计。
8. 手机点击急停 → `session.cancel`；插件调用 `sessionController.cancel`。

## 4. 审批流

```text
DSH tool call
  → plugin tools/pre-execute (prepend)
  → 高风险：{ kind: 'ask', reason }
  → DSH approval/request
  → plugin 的 approval answerer (prepend)
  → 加密 approval.request → 手机
  → 手机 UserAuth 生物认证
  → approval.decision → allowed-once / rejected
  → 工具执行或跳过
```

- 插件用 `riskByCall` 记住真实参数，审批 Sheet 显示 **命令** 和风险等级。
- 180 秒无决定 → `cancelled`，Fail-Safe。
- 审批只在当前 turn 有效，不产生持久授权。

## 5. 状态与持久化

- 手机：`AppStore` 是唯一 UI 状态中心；RDB 保存设备、任务缓存、审计；HUKS 保存设备令牌与 pairing secret。
- 插件：`~/.dsh/remoteagent/sessions.json` 保存最近远程会话摘要（0600）；完整执行日志在 DSH Session 持久化中。
- 中继：无业务状态；设备 token 无状态，pair code 仅内存；重启后已配对 token 仍可用（epoch 未变）。
- 插件重启：`reconcileSessions()` 把没有 live Agent 的 `running` 会话标为 interrupted，避免手机永远显示执行中。

## 6. 中继

- `pair/start` → 6 位 code + agent token；电脑端本地生成 pairing secret 并附加到二维码。
- `pair/complete` → controller token。
- WSS：`/agent/v1?deviceId=&role=&v=2`，`Authorization: Bearer` 或子协议 token。
- 只回显客户端请求的 `Sec-WebSocket-Protocol`（HarmonyOS 的硬性要求）。
- 心跳 25s/90s；单帧 1 MiB；无 permessage-deflate。

## 7. 失败与降级

| 失败 | 行为 |
| --- | --- |
| 中继/电脑离线 | 手机明确展示离线，指数退避重连；不伪造任务 |
| 配对码过期 | 控制台刷新；手机提示重新扫码 |
| HUKS 不可用 | 拒绝保存配对凭证，提示“本机安全存储不可用” |
| 生物识别失败 | 提示；可在设置关闭强制验证后手动确认 |
| 插件重启 | 未完成会话标中断；新 DSH 启动自动重连 |
| 电脑端无工作区 | 手机提示先在 DSH 打开项目目录 |

## 8. 非目标

- 不在手机运行模型或工具。
- 不复制工作区到云端。
- 不替代 DSH 的模型/插件/权限系统。
- 不在中继解析任务或产物。
