# RemoteAgent「随手派」

![App icon](docs/icon-preview.png)

> 面向鸿蒙高净值职场人与开发者的**隐私优先型跨端 AI 遥控工作台**：
> 用一句话把电脑上的活派出去，在实况窗里盯进度，高危动作手机端二次审批。

本仓库是「随手派」HarmonyOS 主控端的完整 ArkTS 工程，参考同工作区已上架的 PrismPlayer 工程规范实现：纯血 ArkUI（V2 状态管理）、
纯单色 shadcn Zinc 设计体系、三 Tab 收敛架构、平板/折叠屏/PC 自适应。
配套的 `remoteagentd` 电脑端守护进程协议见 [docs/protocol.md](docs/protocol.md)。

- 应用名：随手派 RemoteAgent
- BundleName：`tech.zhongbei.remoteagent`
- 版本：1.0.0 (1000000)
- 目标设备：手机 / 折叠屏 / 平板 / 鸿蒙 PC（2in1）
- 目标 SDK：HarmonyOS 6.0+（`targetSdkVersion 26.0.0`，`compatibleSdkVersion 6.0.0(20)`）
- 构建环境：DevEco Studio 26.0.0+ / HarmonyOS 7 SDK（hvigor 26.0.0）

> 本机验证（2026-11-28）：DevEco Studio 6.1.1 + HarmonyOS 6.1.1 SDK / API 24 构建通过；`build-profile.json5` 的 target/compile SDK 为 `6.1.1(24)`，`modelVersion` 为 `5.0.0`。

---

## 1. 功能概览

| 模块 | 已实现能力 |
| :--- | :--- |
| 派活 | 文字 / 端侧语音转写 / 快捷模板 / 小艺意图演示入口 / 桌面服务卡片一键派发 |
| 计划 | AI 计划预览、步骤时长与风险标签、沙箱目录展示、批准 / 取消 |
| 执行 | 端侧演示引擎逐步执行、2vp 进度条、步骤流实时状态、快照请求、一键急停 |
| 审批 | L3 高危挂起、180s 倒计时、UserAuth 指纹/人脸（无生物特征设备自动退回手动确认）、一次性审批凭证 |
| 产物 | Markdown / TXT 报告与加密桌面截图预览、保存至文件、系统分享 |
| 实况窗 | Live View Kit 进度/待审批胶囊（无权益时自动降级为 App 内胶囊）；锁屏点击直达任务/审批 |
| 任务记录 | 已完成 / 中断急停筛选、执行摘要、审计哈希链校验 |
| 能力 | 8 条内置工作流、MCP 权限沙箱开关与风险说明、定时任务/模板市场入口 |
| 设备 | 扫码配对（Scan Kit）、6 位双端安全码、设备证书指纹、单方面吊销、直连/中继/离线状态 |
| 安全 | HUKS AES-256-GCM 本地加密仓、BYOK 密钥加密、抹除全部数据、隐私弹窗、审计日志 |
| 商业化 | IAP Kit 自动续期订阅（¥24/月、¥138/年）、恢复购买、Pro 权益门控 |
| 模型 | 官方托管 / DeepSeek BYOK / OpenAI 兼容 / Ollama 四种引擎配置 |
| 多端 | 手机 3 Tab、平板/PC 侧栏、折叠屏断点滞回、卡片自适应 2×2 / 2×4 |

> **演示引擎说明**：当前源码内置端侧演示引擎（`AgentEngine`），完整复刻
> Plan → Execute → Observe → Approval → KillSwitch 状态机，用于在没有部署
> `remoteagentd` 的模拟器/真机上走通全链路。协议层字段与真实守护进程一致，
> 接入时只需把 `setTimeout` 事件替换为 WSS/局域网帧（见 [docs/protocol.md](docs/protocol.md)）。

---

## 2. 设计语言

对标 **Linear × shadcn/ui (Zinc) × Raycast × WorkBuddy**，执行「克制的掌控感（Calm Monochrome Command）」：

- **92% 中性无彩色阶 + 8% 纯黑白主操作**，仅在在线 / 待审批 / 急停使用 6vp 语义微圆点。
- 全部图标为单路径 SVG（16vp 占位），避免 `SymbolGlyph` 的 advance box 小于字号导致评审尺寸不达标。
- 页面结构对齐 HarmonyOS HDS：`Navigation` 26fp 大标题、Search 36vp、SegmentButton 34vp、ListItemGroup 52vp、bindSheet 28vp 顶部圆角、CustomDialog 24vp。
- 全局等宽数字对齐（`Formatters` 统一格式化），终端日志使用 monospace。
- 设计 Token 与实现映射见 [docs/design-audit.md](docs/design-audit.md)。

---

## 3. 工程结构

```text
RemoteAgent/
├── AppScope/                         # 全局配置 + 分层应用图标
├── entry/
│   └── src/main/
│       ├── module.json5              # 权限、Ability、Form、Backup
│       ├── ets/
│       │   ├── entryability/         # 首帧主题 / 窗口断点 / 卡片与实况窗意图
│       │   ├── entryformability/     # 服务卡片数据源
│       │   ├── entrybackupability/   # 云备份
│       │   ├── widget/pages/         # 2×2 / 2×4 一键派活卡片
│       │   ├── common/               # Tokens、模型、断点、目录、Markdown
│       │   ├── components/           # 通用 UI、任务流卡片、审批/计划/设备面板
│       │   ├── pages/                # Index + 7 个独立页面
│       │   ├── services/             # Store、Engine、DB、HUKS、IAP、LiveView、Voice…
│       │   └── views/                # 3 个 Tab 视图
│       └── resources/                # 明暗色板、字符串、SVG、协议正文、演示截图
├── docs/
│   ├── architecture.md               # 分层、状态机、数据流
│   ├── protocol.md                   # 配对 / E2EE / 任务 / 审批 / 急停 协议
│   ├── design-audit.md               # 设计与上架评审自检
│   └── build.md                      # 构建、签名、真机验收
└── scripts/
    ├── build-signed-hap.sh           # hvigor + hap-sign-tool 手动签名模板
    └── check-project.py              # 静态一致性检查（资源 / 导入 / 页面）
```

---

## 4. 快速开始

环境：DevEco Studio 26.0.0+（HarmonyOS 7 SDK）、Node.js 18+、Java 17（签名工具）。

```bash
# 1) 命令行构建未签名 HAP
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$PATH"
hvigorw --mode module -p module=entry@default -p product=default assembleHap --no-daemon

# 2) 配置签名（详见 docs/build.md）
#    把 .p12 / .cer / .p7b 放在 .local/，不要提交仓库
BUILD_MODE=debug ./scripts/build-signed-hap.sh

# 3) 安装并启动
hdc -t <device> install -r .local/remoteagent-debug-signed.hap
hdc -t <device> shell "aa start -a EntryAbility -b tech.zhongbei.remoteagent"
```

也可以在 DevEco Studio 中直接打开 `RemoteAgent/`，使用自动签名运行。

> IAP 订阅、Live View、小艺意图需要 AGC 侧配置与权益；未配置时应用会自动降级
> （IAP 显示不可用、实况窗退回 App 内胶囊、小艺入口为演示面板），不影响其余功能验收。
> Push Kit 推送桥接尚未接入，当前由实况窗与前台刷新承担状态提醒。

---

## 5. 60 秒演示路径

1. 启动 → 阅读隐私弹窗 → 「同意并继续」（首次自动加载演示电脑与一条演示任务）。
2. 派活页点「清理下载目录」→ 查看 4 步执行计划 → 「批准并开始」。
3. 进度走到移除安装包时自动挂起 → 弹出安全审批 → 指纹/人脸（模拟器无生物特征时手动确认）。
4. 点击指纹旁的「跳过步骤」可验证 Fail-Safe；点击「急停任务」可验证 Kill Switch。
5. 完成后点任务卡「完成」→「最近任务」/任务详情查看计划、日志、产物。
6. 任务详情内请求「桌面快照」→ 查看加密回传的截图 → 保存至文件。
7. 能力页切换 MCP 开关、搜索工作流；设置页切换外观、导出备份、查看审计哈希链。
8. 设置 → 随手派 Pro → 查看订阅权益（模拟器无 IAP 时按钮会明确提示不可用）。

---

## 6. 安全与合规要点

- **端到端加密**：AES-256-GCM 载荷 + Ed25519 身份签名 + X25519/HKDF 会话密钥（协议详见 `docs/protocol.md`）。
- **最小权限**：首次安装零目录授权；电脑端只能访问用户显式勾选的沙箱目录。
- **三级风险**：L1 只读自动放行；L2 计划确认后放行；L3 强制挂起 + 手机端生物认证 + 一次性凭证（3 分钟 TTL）。
- **Fail-Safe**：审批超时自动拒绝；全局急停保留审计；删除优先进入系统回收站。
- **本地安全存储**：设备私钥 / BYOK Key 仅存 HUKS（AES-256-GCM，不可导出）；审计日志 SHA-256 哈希链。
- **隐私**：0 广告/追踪 SDK；不存储语音音频、任务正文、文件内容与截图到云端。
- **合规文件**：用户协议、隐私政策、个人信息收集清单、第三方共享清单、会员服务协议全部随包内置。
- **无障碍**：语义化 `accessibilityText` 建议（见设计自检表）、48vp 触控热区、系统字体缩放与屏幕朗读适配。

---

## 7. 中继服务

本仓库新增了 `server/relay`：一个无第三方依赖的 WSS 中继，只按 `deviceId` 配对 controller / agent 并转发密文帧，不解析任务内容、不落盘、不记录 payload。

已部署入口：

```text
wss://ali.rwecho.top/agent/v1?deviceId=<id>&role=controller|agent
Authorization: Bearer <RELAY_SECRET>
```

健康检查：

```bash
curl https://ali.rwecho.top/agent/health
# {"ok":true,"rooms":0,"now":...}
```

`RELAY_SECRET` 只保存在服务器的 `~/workspace/infras/etc/remoteagent/relay.env`（权限 600），不写入仓库；HarmonyOS 客户端还需要接入 relay 连接层，当前仓库仍以端侧演示引擎验收 UI 闭环。

## 8. 已知边界（V1.0）

- `remoteagentd` 电脑端守护进程仍不在本仓库；中继服务已在 `server/relay` 提供，但主控端 WebSocket 连接层尚未接入。
- Intents Kit 正式意图注册、Push Kit 推送桥接、手表 Wear Engine 需要 AGC 应用权限与服务端配合，当前提供演示入口与协议占位。
- IAP 商品 ID 需在 AGC 创建同名的自动续期订阅商品；客户端仅解码 JWS 做本地展示，正式版必须由服务端验签并接入 AGC 订阅通知。
- 定时任务为 Pro 权益入口，Cron 执行内核随守护进程迭代。
- 协议文本中的运营者、注册地址、在线隐私政策 URL 与 ICP 备案号为占位，上架前必须替换为真实资质。

---

## 8. 联系

- 客服 / 隐私 / 商务：`hello@zhongbei.tech`
- 版本：`Version 1.0.0 · 粤ICP备2026058800号-1A`
