# RemoteAgent Relay

RemoteAgent 的跨网段 WSS 中继。只按 `deviceId` 配对 controller / agent 并转发不透明帧，不解析任务内容、不落盘、不记录 payload。

## 运行

```bash
docker build -t remoteagent-relay .
docker run -d --name remoteagent-relay \
  --restart unless-stopped \
  -p 127.0.0.1:8787:8787 \
  -e RELAY_SECRET="$(openssl rand -hex 32)" \
  remoteagent-relay
```

生产环境建议由 Caddy/Nginx 终止 TLS，容器只监听内网端口。

## Caddy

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

## 客户端连接

```text
wss://ali.rwecho.top/agent/v1?deviceId=<id>&role=controller
Authorization: Bearer <secret>
wss://ali.rwecho.top/agent/v1?deviceId=<id>&role=agent
Authorization: Bearer <secret>
```

- `deviceId`：仅允许 `[A-Za-z0-9_-]`，1–64 位。
- 同一 `deviceId` 只保留一个 controller 和一个 agent；重连会替换旧连接。
- 最大单帧 1 MiB；心跳 30s，90s 无数据断开。
- 优先用 `Authorization: Bearer <RELAY_SECRET>`；为兼容可用 `?token=`，但 URL 可能被代理日志记录。正式版应升级为每设备短期令牌。

## 健康检查

```bash
curl https://ali.rwecho.top/agent/health
# {"ok":true,"rooms":0,"now":...}
```
