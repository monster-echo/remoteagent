# RemoteAgent 主控端 ↔ remoteagentd 协议（V1）

> 本协议既描述已实现的演示引擎字段，也作为 `remoteagentd` 守护进程与云中继的对接契约。
> 实现状态：配对二维码 / 审批载荷 / 审计链字段与本文一致；WSS 帧层待守护进程接入。

## 1. 角色与连接

- **主控端**：HarmonyOS 手机 / 折叠屏 / 平板 / 鸿蒙 PC，本仓库。
- **被控端**：`remoteagentd`，运行于 macOS / Windows / HarmonyOS PC，拥有本地文件与工具权限。
- **中继**：仅按 `deviceId` 转发密文帧，持有 TLS 证书，不持有设备私钥。

连接优先级：

1. 同局域网 mDNS `_remoteagent._tcp.local` → `wss://<lan-ip>:47821/agent/v1`
2. 鸿蒙同账号近场 → 分布式软总线（待接）
3. 跨网段 → `wss://relay.zhongbei.tech/agent/v1`（TLS 1.3）
4. 全部不可达 → 标记设备离线

心跳 10s，RTT 取最近 5 次中位数；断线后指数退避 1s → 30s。

## 2. 配对

### 2.1 二维码载荷

电脑端生成，120s 有效：

```json
{
  "v": 1,
  "id": "dev_7f3a91",
  "name": "Mac Studio",
  "pk": "base64(X25519 ephemeral public key)",
  "sas": "849206",
  "lan": "192.168.1.8",
  "os": "macos",
  "exp": 1764300000000
}
```

也兼容 URI 形态：

```text
remoteagent://pair?v=1&id=dev_7f3a91&name=Mac%20Studio&pk=...&sas=849206&lan=192.168.1.8&os=macos
```

手机端只读取字段，不在二维码里放长期私钥、账号、路径。

### 2.2 密钥协商

1. 电脑端生成临时 `(esk_d, epk_d)`，二维码携带 `epk_d` 与长期身份公钥指纹 `fp_d`。
2. 手机端生成临时 `(esk_m, epk_m)`，计算：
   `K = HKDF-SHA256(ECDH(esk_m, epk_d), salt=fp_d||fp_m, info="remoteagent/v1/session")`
3. `SAS = format6(SHA256(K || fp_d || fp_m))`，两端同时展示，用户目视核对。
4. 核对一致后双方用长期 Ed25519 私钥互签绑定凭证，存入手机 Asset Store/HUKS 与电脑系统钥匙串。
5. 任何失败（过期、SAS 不一致、签名不合法）都清空临时密钥并拒绝配对。

### 2.3 设备证书

```json
{
  "deviceId": "dev_7f3a91",
  "name": "Mac Studio",
  "platform": "macos",
  "ed25519Fingerprint": "A1B2...",
  "certificateSerial": "9F3C...",
  "sandboxDirs": [
    { "path": "~/Downloads", "permission": "read_write" },
    { "path": "~/Work", "permission": "read_write" }
  ],
  "pairedAt": 1764300000000
}
```

吊销为单方面操作：主控端删除本地证书并发送 `pair.revoke`；电脑端收到后立即拒绝该设备所有帧。

## 3. 帧格式

所有业务帧：

```json
{
  "v": 1,
  "type": "step.progress",
  "seq": 42,
  "ts": 1764300000000,
  "taskId": "task_9a2f",
  "nonce": "base64(12B)",
  "payload": { "...": "..." },
  "sig": "base64(ed25519)"
}
```

- `seq`：单调递增，接收端丢弃 `seq <= lastSeq`（防重放）。
- `ts`：毫秒时间戳，与服务端偏差超过 120s 拒绝。
- `nonce`：每条业务帧随机 12 字节；AES-256-GCM 不允许复用。
- `sig`：发送方对 `v|type|seq|ts|taskId|payload` 的 Ed25519 签名。
- 加密：AES-256-GCM，AAD = `v|type|seq|ts|taskId`；密文为 payload 序列化结果。

控制帧（kill / pair.revoke）使用高优先级通道，不参与普通任务队列。

## 4. 任务帧

### 4.1 plan.request（手机 → 电脑）

```json
{
  "prompt": "整理下载文件夹并删掉 7 天前的安装包",
  "templateId": "clean",
  "context": {
    "sandboxDirs": ["~/Downloads", "~/Work"],
    "mcpTools": ["filesystem", "shell", "screen"]
  },
  "locale": "zh-CN"
}
```

### 4.2 plan.generated（电脑 → 手机）

```json
{
  "planId": "plan_91b",
  "title": "清理下载目录",
  "steps": [
    {
      "stepId": "s1",
      "index": 0,
      "title": "扫描 ~/Downloads",
      "tool": "filesystem.scan",
      "risk": "L1_LOW",
      "plannedMs": 900,
      "targets": [],
      "commandHash": ""
    },
    {
      "stepId": "s3",
      "index": 2,
      "title": "移除 12 个旧安装包",
      "tool": "filesystem.trash",
      "risk": "L3_HIGH",
      "plannedMs": 900,
      "targets": ["~/Downloads/Xcode_16_beta.dmg", "..."],
      "commandHash": "9F2A..."
    }
  ]
}
```

手机端展示计划，用户点击「批准并开始」后发送 `plan.confirm`（携带 `planId` 与用户确认签名）。

### 4.3 step.progress（电脑 → 手机）

```json
{
  "planId": "plan_91b",
  "stepId": "s2",
  "status": "running",
  "progress": 52,
  "metric": "64 项",
  "log": "归档 64 个文件 → Docs/ Media/ Archives/"
}
```

### 4.4 step.result（电脑 → 手机）

```json
{
  "planId": "plan_91b",
  "stepId": "s3",
  "status": "done",
  "durationMs": 812,
  "metric": "1.84 GB",
  "artifacts": []
}
```

### 4.5 task.completed（电脑 → 手机）

```json
{
  "planId": "plan_91b",
  "durationMs": 42120,
  "report": "summary_1128.md",
  "artifacts": [
    { "name": "summary_1128.md", "mime": "text/markdown", "size": 812, "sha256": "..." },
    { "name": "desktop_snap_0941.png", "mime": "image/png", "size": 88210, "sha256": "..." }
  ]
}
```

产物分片下载走 `artifact.fetch`，按 `sha256` 校验后落盘；单文件免费版上限 20MB，Pro 200MB。

## 5. 高危审批

### 5.1 risk.approval.request（电脑 → 手机）

```json
{
  "approvalId": "ap_3f8a",
  "taskId": "task_9a2f",
  "stepId": "s3",
  "deviceId": "dev_7f3a91",
  "riskCategory": "file_delete",
  "title": "移除 12 个旧安装包",
  "summary": "文件删除 · Mac Studio · 沙箱路径校验通过",
  "targets": ["~/Downloads/Xcode_16_beta.dmg", "..."],
  "command": "trash ~/Downloads/*.dmg ~/Downloads/*.pkg --older-than 7d",
  "commandHash": "9F2A...",
  "createdAt": 1764300000000,
  "expiresAt": 1764300180000
}
```

### 5.2 risk.approval（手机 → 电脑）

```json
{
  "approvalId": "ap_3f8a",
  "taskId": "task_9a2f",
  "stepId": "s3",
  "commandHash": "9F2A...",
  "decision": "APPROVE",
  "issuedAt": 1764300060000,
  "deviceSignature": "base64(ed25519)"
}
```

电脑端必须校验：

1. `approvalId/stepId/commandHash` 与挂起请求完全一致；
2. `issuedAt <= expiresAt` 且当前时间未过期；
3. 签名对应当前已绑定设备的 Ed25519 公钥；
4. 同一 `approvalId` 未被消费（单次有效，落盘去重）。

任意校验失败 → 拒绝并记录审计，不执行命令。

### 5.3 超时

客户端倒计时与电脑端 `expiresAt` 双重兜底；超时自动拒绝，步骤标记 `skipped`，任务继续后续步骤或在最后生成“未执行删除”的报告。

## 6. 急停

`kill.switch` 为控制帧：

```json
{
  "taskId": "task_9a2f",
  "action": "SIGTERM_GROUP",
  "requestedAt": 1764300120000
}
```

电脑端收到后向执行子进程组发送 SIGTERM / Job Object Terminate，等待 2s 后 SIGKILL；已执行动作写审计；手机端把 running/approval 步骤标记 `cancelled`，状态 `stopped`。

## 7. 审计

电脑端本地 JSONL：

```json
{"ts":1764300060000,"taskId":"task_9a2f","stepId":"s3","action":"trash","targets":["..."],"approvalId":"ap_3f8a","result":"ok","prev":"A1B2...","hash":"C3D4..."}
```

手机端审计表同样使用 SHA-256 哈希链；两端可按 `taskId` 对账。审计保留 30 天，可一键清空。

## 8. 错误码

| code | 含义 | 客户端行为 |
| :--- | :--- | :--- |
| 4001 | 计划超时未确认 | 丢弃任务，提示重新派活 |
| 4002 | 沙箱路径越权 | 终止任务，审计标红 |
| 4003 | 非白名单命令 | 转为 L3 审批或拒绝 |
| 4004 | 审批超时 | 跳过步骤，继续 |
| 4005 | 审批签名无效 | 拒绝执行并告警 |
| 4006 | 子进程终止失败 | 提示用户手动检查电脑端 |
| 4007 | 产物校验失败 | 重试一次，仍失败则标记失败 |
| 4010 | 设备离线 | 进入待重连队列（最多 5 分钟） |

## 9. 版本策略

- 主版本 `v` 不兼容变更时递增；同主版本内新增字段必须可选。
- 手机端对未知 `type` 帧静默忽略并记录 debug 日志。
- 电脑端对 `v` 不匹配的帧返回 `protocol.error` 并提示升级。
