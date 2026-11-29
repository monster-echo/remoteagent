# RemoteAgent Relay v2

RemoteAgent 的跨网 WSS 中继。它只做三件事：

1. 用一次性配对码把手机（controller）和电脑（agent）放进同一个 `deviceId` 房间；
2. 用 HMAC 签名的短期设备令牌校验连接；
3. 转发不透明帧，不解析任务、不落盘、不记录 payload。

端到端加密由手机和电脑完成（AES-256-GCM，密钥来自电脑生成、二维码携带的 32 字节 pairing secret）。中继只看到 `{t:"enc",iv,data}`。

## 生产部署

```bash
docker build -t remoteagent-relay .
docker run -d --name remoteagent-relay \
  --restart unless-stopped \
  -p 127.0.0.1:8787:8787 \
  -e RELAY_SECRET="$(openssl rand -hex 32)" \
  -e PUBLIC_URL="https://ali.rwecho.top" \
  remoteagent-relay
```

生产环境由 Caddy/Nginx 终止 TLS，容器只监听内网端口。Caddy 示例：

```caddyfile
ali.rwecho.top {
  handle /agent/* {
    reverse_proxy remoteagent-relay:8787
  }
  handle {
    respond "Not Found" 404
  }
}
```

Caddy 必须转发 `Upgrade` / `Connection` 头，并允许 `Authorization`。不要在 Caddy 层改写 `Sec-WebSocket-Protocol`。

## 配对接口

### 1. 电脑申请配对码

```http
POST /agent/v1/pair/start
Content-Type: application/json

{"deviceId":"optional-existing-id","deviceName":"Mac Studio","platform":"macos"}
```

返回：

```json
{
  "deviceId": "dev_…",
  "deviceToken": "<agent JWT>",
  "pairCode": "123456",
  "pairUrl": "remoteagent://pair?v=2&relay=wss%3A%2F%2F…&deviceId=…&code=123456&name=…&platform=macos",
  "expiresAt": 179596…
}
```

电脑端随后在 `pairUrl` 末尾追加 `&key=<32-byte-base64url-pairing-secret>`。**key 不发送给中继**。

### 2. 手机完成配对

```http
POST /agent/v1/pair/complete
Content-Type: application/json

{"deviceId":"dev_…","code":"123456"}
```

返回 controller token。配对码一次性、10 分钟有效、6 次错误锁定。

### 3. 建立连接

```http
GET /agent/v1?deviceId=dev_…&role=controller|agent&v=2
Upgrade: websocket
Authorization: Bearer <deviceToken>
```

电脑端也可以把 token 放在 `Sec-WebSocket-Protocol` 的第二项（`remoteagent.v2, <token>`）。服务端只在客户端请求了 `remoteagent.v2` 时回显该子协议；未请求时不得回显，否则 HarmonyOS WebSocket 会拒绝握手。

### 4. 解除绑定

```http
POST /agent/v1/pair/revoke
Authorization: Bearer <agent-token>
```

递增设备 epoch 并踢掉 controller；需重新配对。

## 效率与可靠性

- **单条长连接**：手机与电脑各一条 WSS，不按任务建连；任务复用同一条连接。
- **就近接入**：生产建议在华南/华东/香港/新加坡部署多套 relay，用 GeoDNS 或 Anycast 把 `ali.rwecho.top` 解析到最近入口；配对 token 跨区无状态。
- **TLS 会话复用**：Caddy 开启 HTTP/2/3 与 session tickets；WSS 握手成本约为一次 TLS RTT。
- **应用层心跳**：插件/手机每 20s 发加密 ping；RTT 在手机端展示。
- **背压与上限**：单帧 1 MiB；中继对超过上限的连接发 1009 并断开；生产建议控制日志/产物走文件下载而不是帧。
- **断线重连**：双方指数退避（0.8s → 30s），重连后重新握手并拉取 snapshot。
- **自动重连**：插件在 `error` 和 `close` 两个分支都调度重连；避免只处理 close 导致“永久离线”。
- **不压缩密文**：AES-GCM 密文不可压缩；不要开启 permessage-deflate，避免 CPU 浪费。
- **同局域网 P2P（规划）**：插件可在同一 Wi-Fi 暴露短期 LAN 端点，手机优先直连、失败回落中继；当前版本统一走中继，保证可运维性。

## 健康检查

```bash
curl https://ali.rwecho.top/agent/health
# {"ok":true,"v":2,"rooms":1,"devices":2,...}
```

## 安全边界

- `RELAY_SECRET` 只存在服务器；客户端只持有设备 token。
- 设备 token 默认 30 天；撤销/换机时由电脑端 `pair/revoke` 递增 epoch。
- 任务正文、文件、命令、模型输出均由端到端密钥保护；中继仍能看到连接元数据（设备 ID、时间、流量大小）。
- 生产部署建议：Redis/Postgres 持久化设备与撤销表、TLS 终止层限流、按 IP/设备限速、审计连接元数据但绝不记录 payload。

## 测试

```bash
python3 test_relay.py          # 本地起 relay，走完整配对 + 双向帧
RELAY_URL=... python3 test_relay.py  # 对已部署实例做冒烟
```
