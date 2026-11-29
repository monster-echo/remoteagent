# RemoteAgent 协议 v2

本文描述手机、电脑端 DSH 插件与 relay 之间的真实协议。旧版 `remoteagentd`/本地演示协议已废弃。

## 1. 配对

### 1.1 电脑申请

```http
POST {relayHttp}/agent/v1/pair/start
Content-Type: application/json

{"deviceId":"optional","deviceName":"Mac Studio","platform":"macos"}
```

返回：

```json
{
  "deviceId": "dev_…",
  "deviceToken": "<agent HMAC token>",
  "pairCode": "123456",
  "pairUrl": "remoteagent://pair?v=2&relay=wss%3A%2F%2F…&deviceId=…&code=…&name=…&platform=macos",
  "expiresAt": 1796000000000
}
```

插件在本地生成 32 字节 `pairSecret`，把 `&key=<base64url>` 追加到 pairUrl 并生成二维码。**key 不上传 relay。**

### 1.2 手机完成

```http
POST {relayHttp}/agent/v1/pair/complete

{"deviceId":"dev_…","code":"123456"}
```

返回 `deviceToken`（controller）、`deviceName`、`relayUrl`。配对码一次性、600s 有效、6 次错误锁定。

### 1.3 连接

```text
wss://host/agent/v1?deviceId=<id>&role=controller|agent&v=2
Authorization: Bearer <deviceToken>
```

电脑端也可以用 `Sec-WebSocket-Protocol: remoteagent.v2, <token>`。服务端只在请求了 `remoteagent.v2` 时回显子协议；未请求时不得回显（HarmonyOS 会以 code 200 拒绝）。

### 1.4 撤销

```http
POST {relayHttp}/agent/v1/pair/revoke
Authorization: Bearer <agent-token>
```

epoch + 1；旧 controller token 与旧连接失效。

## 2. 加密帧

应用层所有消息（包括 `hello` / `snapshot` / `ping`）都是：

```json
{
  "t": "enc",
  "v": 2,
  "iv": "<12-byte base64url>",
  "data": "<ciphertext||16-byte GCM tag base64url>"
}
```

- 算法：AES-256-GCM，key = pairing secret 的 32 字节原始值。
- AAD：空；IV 随机 12 字节；tag 16 字节。
- 明文：UTF-8 JSON 对象。
- relay 只转发该对象，不解析。

`relay/ready`、`relay/peer`、`relay/offline` 是 relay 控制帧，明文；除此之外不接受明文应用帧。

## 3. 应用消息

### 3.1 握手 / 快照

| t | 方向 | 字段 |
| --- | --- | --- |
| `hello` | 双向 | `v, role, deviceName, platform, pluginVersion, dshVersion, approvalMode` |
| `snapshot` | 电脑→手机 | `device, workspaces[], sessions[], activeSessionId` |
| `automation.snapshot` | 电脑→手机 | `automations[]` |
| `ping` / `pong` | 双向 | `ts` |

### 3.2 会话

| t | 方向 | 字段 |
| --- | --- | --- |
| `session.create` | 手机→电脑 | `workspaceId, clientSessionId, prompt` |
| `session.created` | 电脑→手机 | `clientSessionId, session{}` |
| `session.updated` | 电脑→手机 | `session{}` |
| `session.prompt` | 手机→电脑 | `sessionId, text`（继续会话） |
| `session.cancel` | 手机→电脑 | `sessionId` |
| `session.history` | 手机→电脑 | `sessionId` |
| `session.event` | 电脑→手机 | `sessionId, event{type,...}` |

`session{}`：

```json
{
  "sessionId": "…",
  "workspaceId": "…",
  "title": "…",
  "prompt": "…",
  "status": "running|awaiting_approval|completed|stopped|failed",
  "createdAt": 0,
  "updatedAt": 0,
  "stepCount": 0,
  "lastText": "…",
  "errorText": "…",
  "cwd": "…"
}
```

`session.event.type`：

- `session/start`
- `turn/start`
- `step/start`
- `tool/call` → `step{callId,name,command,startedAt,status}`
- `tool/result` → `step{...result,isError,durationMs}`
- `assistant/message` → `text`
- `turn/end` → `status, error`
- `deliverables/presented` / `workspace/changes`

### 3.3 审批

电脑→手机：

```json
{
  "t": "approval.request",
  "approvalId": "uuid",
  "callId": "…",
  "sessionId": "…",
  "toolName": "bash",
  "reason": "…",
  "command": "rm -f …",
  "riskLevel": "L3_HIGH",
  "riskCategory": "shell_exec",
  "expiresAt": 1796000000000
}
```

手机→电脑：

```json
{"t":"approval.decision","approvalId":"uuid","decision":"approve|reject"}
```

电脑端回 `allowed-once` / `rejected`；手机收到 `approval.cancelled` 时关闭 Sheet。

### 3.4 自动化

| t | 方向 | 字段 |
| --- | --- | --- |
| `automation.run` | 手机→电脑 | `automationId` |
| `automation.toggle` | 手机→电脑 | `automationId, active` |
| `automation.snapshot` | 电脑→手机 | `automations[]` |

### 3.5 错误

```json
{"t":"error","error":"…"}
```

手机端显示 bridgeMessage；电脑端写 `~/.dsh/remoteagent/bridge.log`，不泄露密钥/完整 token。

## 4. 版本与兼容

- 帧版本固定 `v=2`；未知 `t` 忽略/回错误。
- DSH Session 的完整 event 结构不直接跨端：插件只发送稳定子集，避免 DSH 升级导致手机崩溃。
- 旧 `remoteagent://pair?v=1` 链接拒绝，提示升级电脑端。
