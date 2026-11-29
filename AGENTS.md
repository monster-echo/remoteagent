# RemoteAgent 工程记忆

适用 `RemoteAgent`（tech.zhongbei.remoteagent）与电脑端 DSH 插件。只记代码里看不出来、下次会再踩的经验。

## 构建 / 装机 / 截图

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_SDK_HOME/default/openharmony/toolchains:$PATH"
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon

# 模拟器允许 bm install 未签名 HAP；真机/上架必须签名
hdc -t 127.0.0.1:5555 install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc -t 127.0.0.1:5555 shell "aa start -a EntryAbility -b tech.zhongbei.remoteagent"
hdc -t 127.0.0.1:5555 shell "snapshot_display -f /data/local/tmp/ra.jpeg"
hdc -t 127.0.0.1:5555 file recv /data/local/tmp/ra.jpeg /tmp/ra.jpeg
```

- 控件定位用 `uitest dumpLayout`，`bounds` 是物理 px；截图 px ÷ density = vp。
- `uitest uiInput inputText x y 'text'` 需要先点输入框；模拟器首次会弹小艺输入法隐私/布局向导，先完成。
- 真实签名材料不在仓库；没有 AGC 凭据时不要声称“可上架 HAP 已生成”。

## 静态检查

```bash
python3 scripts/check-project.py   # 必须 结论：PASS
```

## 架构约定（改动前必读）

- **手机端不执行任务**。真实执行在 `pc/dsh-remoteagent`（DSH Host 插件）。不要恢复本地 mock `AgentEngine` 作为主路径。
- `AppStore` 是手机唯一 UI 状态中心；`BridgeClient` 负责 WSS/E2EE/重连，页面只读 store。
- **创建 DSH 会话必须走 `ctx.sessionController.create({ workspaceId, sessionId? })`**：它应用 standard agent preset 与默认模型。直接 `ctx.agents.create` 会得到没有文件/终端工具的裸 Agent（已踩）。
- **`sessionController.prompt` 公开签名是 `(request, signal)`**，第二个参数是 `AbortSignal`，不是 source；传 `{kind:'user'}` 会报 `signal.throwIfAborted is not a function`。传 `new AbortController().signal`。
- DSH 可能规范化 sessionId；插件在 `session.created` 回传 `clientSessionId`，手机用 `DshSession.requestedSessionId` 重映射任务 ID，否则事件全丢。
- 审批：插件在 `tools/pre-execute`（prepend）返回 `{kind:'ask'}`；在 `approval/request`（prepend）把请求转手机。已批准只对当前 call 生效。
- 插件的 `riskByCall` 保存真实 tool args；审批 UI 显示 command，不要把整个 request 序列化。
- 手机与电脑的 E2EE 密钥是 pairing secret（32 字节 base64url），由电脑生成、二维码携带，**绝不发给 relay**。
- 插件重启时 `reconcileSessions()` 把无 live agent 的 running 会话标中断；否则手机永远转圈。
- 插件 WebSocket 的 `error` 和 `close` 都要调度重连；只处理 close 会“永久离线”（已踩）。

## Relay 约定（server/relay/relay.js）

- 生产入口 `wss://ali.rwecho.top/agent/v1`，Caddy 终止 TLS，只反代 `/agent/*`。
- token 优先 `Authorization: Bearer`；插件用 `Sec-WebSocket-Protocol` 第二项。**只有客户端请求 `remoteagent.v2` 时才回显子协议**；HarmonyOS WebSocket 收到未请求子协议会报 code 200 连接失败（已踩）。
- 不要恢复 query token；token 不得进 URL。
- `pair/start` 给 agent token + code；`pair/complete` 给 controller token；`pair/revoke` 递增 epoch。
- 改动 relay 后 `scp` 到 `ali:/home/echo/workspace/infras/etc/remoteagent/relay.js` 并 `docker restart remoteagent-relay`；`python3 server/relay/test_relay.py` 必须 PASS。
- 删除/重命名变量后用 `node --check`；`token is not defined` 会让所有 upgrade 静默 EOF，Caddy 只显示 502/EOF。

## 设计 / 资源约定

- 色值/尺寸只用 `$r('app.color.*')` / 组件规格；主色是黑白 + 6vp 状态点。
- chevron/返回键统一 `ic_chevron_{right,left}.svg` 16×16vp；不要用 SymbolGlyph 画 chevron。
- 单色 SVG 必须 `fill="#FFFFFF"` + 单路径/同色多路径，方便 `.fillColor(token)`。
- Sheet 内容超过屏高时加 `Scroll` 或抬高 `sheetHeight`。
- 自定义组件 `@Param` 不能叫 `size`/`enabled`（与 CustomComponent 冲突）；用 `markSize`/`dotSize`/`isEnabled`。
- `@BuilderParam` 必须尾随闭包传入；不要写 `trailing: this.xxx`。
- 页面内容不足一屏时 `Scroll` 统一 `.align(Alignment.Top)`。

## 系统能力降级

- Live View：无权益时 `LiveViewService.unavailable=true`，App 内胶囊照常；不弹失败。
- UserAuth：模拟器常无生物特征；`ApprovalSheet` 提示后可关闭“强制生物验证”手动确认，并写审计。
- Core Speech：模拟器可能不支持；只提示直接输入，不伪造转写。
- Scan Kit：模拟器无相机；保留粘贴配对链接入口。
- IAP：AGC 未配置时按钮置灰；正式版权益必须服务端验签。
- HUKS：不可用时拒绝写 `b64:` 回退；配对/备份失败要明确提示。

## 当前产品边界

- 手机端不再自动灌演示数据；旧 demo 设备/任务在 `purgeDemoData()` 中清理。
- 工作区/会话/自动化来自真实 DSH；会话列表来自插件 `sessions.json` + DSH Workspace。
- 正式发版还缺：AppGallery 签名/审核、Windows 实机验证、真实相机扫码、多区域 relay 压测。
- 运行日志：`~/.dsh/remoteagent/bridge.log`；中继日志在 `ali` 的 docker logs；手机 hilog tag `RemoteBridge`/`RemoteStore`。
