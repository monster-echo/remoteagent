# RemoteAgent「随手派」

![App icon](docs/icon-preview.png)

> 手机是遥控器，电脑是工作站。用一句话把任务派给电脑上的 **DeepSeek Harness**，
> 在手机上盯进度、审批高危命令，让 DSH 在真实项目里执行。

RemoteAgent 不是另一个 Agent 运行时，也不复制项目。它由三部分组成：

1. **HarmonyOS 手机端**：工作台、工作区、会话、审批、自动化、Pro 订阅。
2. **DeepSeek Harness 电脑端插件**：在 DSH 中创建真实 Session，使用 DSH 的 Workspace、Tools、Approval、Schedule。
3. **中继**：只做配对与密文转发；任务正文、命令、模型输出端到端加密。

- BundleName：`tech.zhongbei.remoteagent`
- 版本：`1.0.0 (1000000)`
- 手机：HarmonyOS 6.0+（`targetSdkVersion 6.1.1(24)` / `compatibleSdkVersion 6.0.0(20)`）
- 电脑：DeepSeek Harness 桌面版（macOS / Windows）
- 中继：`wss://ali.rwecho.top/agent/v1`（部署说明见 [server/relay](server/relay/README.md)）

---

## 1. 用户如何安装

### 电脑端

1. 从 DeepSeek 官网安装最新版 **DeepSeek Harness**，登录可用的模型账号。
2. 下载 `RemoteAgent-Connect-1.0.0.zip`，解压后运行：
   - macOS：`install-macos.command`
   - Windows：`install-windows.ps1`
3. 打开 DSH → **Settings / 设置 → Plugins / 插件 → Add plugin / 添加插件**，选择脚本输出的目录。
4. 启用「随手派 RemoteAgent」。DSH 会自动打开本地控制台 `http://127.0.0.1:47821/`，显示 6 位配对码和二维码。
5. 手机扫码。首次配对后，电脑端保存设备令牌；以后 DSH 启动即**自动连接中继**，无需再扫码。

电脑端详细说明与排障：[pc/README.md](pc/README.md)。

### 手机端

- **应用市场**：华为应用市场搜索「随手派 RemoteAgent」。正式提交需要 AGC 应用、签名 Profile 与上架审核；源码中的发布检查清单见 [docs/build.md](docs/build.md)。
- **开发/内测**：`hdc install` 安装签名 HAP，或使用 DevEco 直接运行。当前工程的未签名 HAP 可在模拟器通过 `bm install` 验证（仅开发环境）。
- 首次启动：同意隐私政策 → 扫码/粘贴配对链接 → 开始派活。新版本不再自动灌入演示电脑或演示任务。

### 中继（仅自部署时需要）

生产环境已由 Caddy + Docker 承载；自部署：

```bash
cd server/relay
docker build -t remoteagent-relay .
docker run -d --name remoteagent-relay --restart unless-stopped \
  -p 127.0.0.1:8787:8787 \
  -e RELAY_SECRET="$(openssl rand -hex 32)" \
  -e PUBLIC_URL="https://your-domain.example" \
  remoteagent-relay
```

Caddy 只代理 `/agent/*`。完整配对 API、鉴权、效率与安全边界见 [server/relay/README.md](server/relay/README.md)。

---

## 2. DeepSeek Harness 适配

| DSH 概念 | 手机端呈现 | 说明 |
| :--- | :--- | :--- |
| **Workspace** | 工作区 | 电脑上真实项目目录；手机切换工作区，不复制代码 |
| **Session** | 会话 / 任务 | 每次派活创建一个真实 DSH Session；可查看历史 |
| **Agent tools** | 执行步骤 | `tool/call` → 步骤开始；`tool/result` → 步骤完成 |
| **Approval** | 安全审批 | DSH `approval/request` 通过中继转手机；指纹/人脸确认后 `allowed-once` |
| **Schedule** | 自动化 | DSH Automation tasks 的查看、立即运行、暂停/恢复 |
| **Plugins / Models** | 设置 | 模型、Provider、插件由电脑端 DSH 管理，手机不重配 |
| **Workspace changes** | 结果/产物 | 当前版本展示会话结果；文件级产物后续接入 workspace files |

### 首页如何适配

原来的「快捷工作流」改为 **工作区 + 常用指令 + 实时任务 + 最近会话**：

- 顶部：电脑连接状态、中继延迟、当前工作区。
- 中间：正在执行的 DSH 会话（步骤流、进度、急停、审批）。
- 下方：最近会话，直接点进任务详情。
- 底部输入框：把自然语言任务发给 DSH；不再先伪造「执行计划」。

### 功能如何适配

- **计划页** → **步骤页**：步骤来自 DSH 真实 tool calls，而不是本地 mock 计划。
- **Demo AgentEngine** → **BridgeClient + DSH Host plugin**：删除了端侧假执行路径；离线时明确显示「电脑离线」。
- **任务记录** → DSH Session 历史 + 本地缓存；电脑仍是执行记录的唯一权威。
- **模型设置** → 由 DSH 负责；手机不再保存第二套 BYOK。
- **MCP / 工作流目录** → DSH Workspace / Tools / Automation 由电脑端能力提供。

---

## 3. 架构

```text
┌────────────────────┐        WSS + AES-256-GCM        ┌────────────────────┐
│ HarmonyOS 手机端    │  ───────────────────────────▶  │ RemoteAgent Relay  │
│ ArkUI V2 / HUKS     │  ◀───────────────────────────  │ 配对 + 密文转发     │
└────────────────────┘                                 └─────────┬──────────┘
                                                                 │ WSS + AES-256-GCM
                                                                 ▼
                                                     ┌────────────────────┐
                                                     │ DSH Host 插件       │
                                                     │ @zhongbei/dsh-…    │
                                                     └─────────┬──────────┘
                                                               │ ctx.agents / sessionController
                                                               ▼
                                                     ┌────────────────────┐
                                                     │ DeepSeek Harness    │
                                                     │ Workspace / Session │
                                                     │ Tools / Approval    │
                                                     │ Automation          │
                                                     └────────────────────┘
```

### 配对与密钥

1. 电脑插件调用 relay `pair/start`，生成 6 位配对码；同时在本机生成 32 字节 **pairing secret**。
2. 插件把 secret 追加到 `remoteagent://pair?...` 链接，生成二维码；**secret 从不发送给 relay**。
3. 手机扫码，用 code 换 controller token；secret 经 HUKS 加密保存。
4. 双方用 secret 作为 AES-256-GCM 密钥；relay 只看到 `{t:"enc",iv,data}`。
5. 设备 token 为 HMAC 签名、30 天有效；解除绑定递增 epoch 并踢掉 controller。

### 安全

- 手机端：HUKS AES-256-GCM 保存设备令牌/配对密钥；生物识别审批；本地 SHA-256 审计链。
- 电脑端：令牌保存到 DSH credentials（无 credentials 时 `~/.dsh/remoteagent/state.json`，0600）；控制台仅监听 `127.0.0.1`。
- 中继：不解析 payload、不落盘、不记录正文；生产限流、TLS 由 Caddy 终止。
- 高危命令：DSH `tools/pre-execute` 判定 → `ask` → 手机审批；180s 未确认按拒绝处理。

---

## 4. 中继效率

- **单条长连接**：手机/电脑各一条 WSS，任务不重复建连；断线指数退避重连。
- **就近接入**：同一套 relay 可多区域部署（华南/华东/香港/新加坡），GeoDNS 选择最近入口；token 无状态。
- **正确握手**：relay 只在客户端请求 `remoteagent.v2` 时回显子协议。HarmonyOS WebSocket 会拒绝未请求的子协议（`code 200`），这是实测修复项。
- **认证头**：手机用 `Authorization`；插件用子协议传递 token；token 不出现在 URL。
- **心跳与 RTT**：双方 20s 加密 ping；手机显示中继延迟；90s 无数据断链。
- **不压缩密文**：AES-GCM 密文不可压缩，关闭 permessage-deflate 节省 CPU。
- **背压**：单帧上限 1 MiB；大产物走后续文件通道，不塞进事件帧。

---

## 5. 构建与验证

```bash
# 未签名 HAP（DevEco 自带 node + hvigor）
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains:$PATH"
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon

# 静态检查
python3 scripts/check-project.py

# 中继自测（本地起服务，配对 + 双向帧）
python3 server/relay/test_relay.py

# 模拟器安装（开发环境）
hdc -t 127.0.0.1:5555 install -r entry/build/default/outputs/default/entry-default-unsigned.hap
```

本机构建产物（源码之外，位于 `release/`）：

- `RemoteAgent-1.0.0-release-unsigned.hap` — release 模式未签名 HAP，需 AGC 证书签名后才能上架/真机安装。
- `RemoteAgent-Connect-1.0.0.zip` — 电脑端 DSH 插件与安装辅助。

已完成的端到端验证（2026-11-29，HarmonyOS 模拟器 + 真实 DSH + 公网中继）：

- 手机扫码 → 配对 → 自动连接；
- 从手机工作台创建真实 DSH Session（工作区 `arkts`），手机收到 tool 步骤与最终结果；
- 高危 `rm -f` 命令触发手机安全审批；批准后电脑执行并完成；
- 任务完成后写入最近会话，电脑端 DSH 会话可追溯；
- relay 自测 `RELAY_PAIR_OK`；静态检查 `PASS`；HAP 构建 `BUILD SUCCESSFUL`。

尚未执行：AppGallery 正式签名/上架、Windows 端实机安装、真实相机的二维码扫码、长时间弱网压测。详见 [docs/build.md](docs/build.md)。

---

## 6. 工程结构

```text
RemoteAgent/
├── entry/                         # HarmonyOS 手机端 ArkTS
│   └── src/main/ets/
│       ├── common/                # Types / DshTypes / Layout / Theme / Catalog
│       ├── components/            # 任务流、审批、通用列表、输入
│       ├── pages/                 # Index / 任务详情 / 配对 / 设置类页面
│       ├── services/              # AppStore / BridgeClient / BridgeCrypto / HUKS / IAP
│       └── views/                 # 工作台 / 工作区 / 设置
├── pc/
│   ├── dsh-remoteagent/           # DeepSeek Harness Host 插件
│   └── install/                   # macOS / Windows 安装辅助
├── server/relay/                  # 无依赖 WSS 中继 + 测试
├── docs/                          # 架构、协议、构建、设计自检
└── scripts/                       # 构建签名、静态检查
```

---

## 7. 已知边界

- **电脑端插件安装**由 DSH Plugins 页面完成；暂未提交 DSH 插件市场，也没有独立 `.pkg/.exe` 安装器。`RemoteAgent-Connect` 脚本负责复制与引导。
- **正式手机发版**需要 AGC 应用、发布证书/Profile、AppGallery 上架；仓库只包含源码与检查清单，不包含签名材料。
- **自动化创建表单**未在手机端开放；当前支持查看、立即运行、暂停/恢复（由 DSH Schedule 管理）。
- **文件级产物**：当前展示会话结果文本；workspace files 下载/预览是下一步。
- **多区域部署**已具备无状态 token 设计，但当前线上只有 `ali.rwecho.top` 一个入口；生产扩容需要 DNS/多实例运维。
- **正式版服务端验签**：IAP 仍需要服务端 JWS 验签与 AGC 订阅通知；客户端本地解码只用于展示。
- 运营者、地址、在线隐私政策 URL、ICP 备案号为占位，上架前替换为真实资质。

---

## 8. 联系

- 客服 / 隐私 / 商务：`hello@zhongbei.tech`
- 版本：`Version 1.0.0 · 粤ICP备2026058800号-1A`


## UI 评审与 2.0 设计

2026-11-30 通过 OpenCLI ChatGPT 对 6 张真实截图做了独立评审（6.8/10），随后要求它停止评审、直接重新设计。原始意见见 [docs/ui-review-chatgpt.md](docs/ui-review-chatgpt.md)，2.0 设计规范与落地状态见 [docs/ui-redesign-chatgpt.md](docs/ui-redesign-chatgpt.md)。

已落地 2.0 的核心：工作台首屏「大面积派发任务面板」、真实连接状态、审批语义、首启隐私、配对成功检查和设置分组。工作区项目/会话分层、搜索筛选、审批审计折叠和 DesignTokens 重构保留为后续。
