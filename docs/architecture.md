# RemoteAgent 架构说明

## 1. 分层

```mermaid
flowchart TB
    subgraph UI["ArkUI 表现层"]
        Index["Index：3 Tab / 侧栏 / Sheet / Dialog"]
        Views["Dispatch / Capabilities / Settings"]
        Pages["TaskDetail / History / Pairing / Pro / Model / Audit / Legal"]
        Widget["Form Kit 卡片（独立进程）"]
    end

    subgraph State["状态与编排层"]
        Store["AppStore（@ObservedV2 单例）"]
        Engine["AgentEngine（Plan-Execute-Observe）"]
        Live["LiveViewService（系统实况窗 + 降级）"]
        Voice["VoiceInputService（端侧 ASR）"]
        Bio["BiometricAuth（UserAuth）"]
        Iap["IapService（IAP Kit）"]
    end

    subgraph Data["数据与安全层"]
        DB["RemoteDatabase（RDB + Preferences）"]
        Vault["CryptoVault（HUKS AES-256-GCM）"]
        Hash["SHA-256 审计哈希链"]
        WidgetPub["WidgetPublisher（Preferences + FormProvider）"]
    end

    UI --> Store
    UI --> Engine
    Store --> DB
    Store --> Vault
    Store --> Live
    Store --> WidgetPub
    Engine --> Store
    Bio --> Engine
    Voice --> UI
    Iap --> Store
    Pages --> Vault
    Hash --> DB
```

设计原则：

1. **页面只读 Store，动作只走 Store/Engine 的公开方法**；页面不直接改 model，避免状态分叉。
2. **Engine 不依赖 Store 单例**：通过 `AgentHost` 接口回写状态，避免循环导入，也方便未来替换为真实传输层。
3. **持久化显式编解码**：所有实体都有 Snapshot 结构，不直接序列化带 `@Trace` 装饰器的类。
4. **系统能力可降级**：实况窗、IAP、语音、生物识别、扫码全部 `isSupported()` 探测 + try/catch，缺失时不影响主闭环。

## 2. 关键目录

| 层 | 路径 | 职责 |
| :--- | :--- | :--- |
| 入口 | `ets/entryability` | 首帧主题、窗口断点、卡片/实况窗外部意图 |
| 主框架 | `ets/pages/Index.ets` | 3 Tab、侧栏、所有 Sheet/Dialog、路由分发 |
| Tab | `ets/views` | 派活画布、能力列表、设置分组 |
| 独立页 | `ets/pages` | 任务详情/历史、配对、Pro、模型、审计、法律 |
| 组件 | `ets/components` | 设计系统原子组件、任务卡、审批/计划面板、产物预览 |
| 状态 | `ets/services/AppStore.ets` | 设备、任务、MCP、审计、设置、IAP 权益、Listener |
| 引擎 | `ets/services/AgentEngine.ets` | 计划生成、步骤执行、审批挂起、急停、产物组装 |
| 数据 | `ets/services/RemoteDatabase.ets` | RDB 表 + Preferences 设置 |
| 安全 | `ets/services/CryptoVault.ets` | HUKS AES-GCM、SHA-256 |
| 系统 | `ets/services/{LiveView,Biometric,Voice,Pairing,Iap,Widget}*.ets` | Kit 适配与降级 |

## 3. 任务状态机

```mermaid
stateDiagram-v2
    [*] --> awaiting_plan_confirm: dispatch 生成计划
    awaiting_plan_confirm --> running: 用户批准
    awaiting_plan_confirm --> stopped: 取消
    running --> running: 步骤完成 / 进度推进
    running --> awaiting_risk_approval: 命中 L3 高危
    awaiting_risk_approval --> running: 生物认证通过 + 一次性凭证
    awaiting_risk_approval --> running: 跳过 / 超时自动拒绝（步骤 skipped）
    awaiting_risk_approval --> stopped: 急停
    running --> stopped: 急停
    running --> completed: 全部步骤完成
    running --> failed: 应用重启 / 异常中断
    completed --> [*]
    stopped --> [*]
    failed --> [*]
```

约束：

- 同一时刻仅允许一个活跃任务；新任务在旧任务结束后才能下发。
- L3 步骤永远单独审批，审批凭证绑定 `taskId + stepId + commandHash + expiresAt`，不可复用。
- 审批倒计时 180s，客户端倒计时与 `expiresAt` 双重校验；超时按 Fail-Safe 跳过。
- 急停立即清空所有 setTimeout/Interval，终止当前子进程组（真实守护进程）并写审计。
- 应用重启后，数据库中仍为 running/awaiting 的任务统一标记 `failed`，保留日志供追溯。

## 4. 数据模型

```text
PairedDevice 1 ─── n RemoteTask 1 ─── n TaskStep
                              │            └── RiskApprovalRequest（0..1，仅活跃审批）
                              ├── n TaskArtifact
                              └── n TaskLogLine

AuditRecord：SHA-256(prevHash | ts | category | title | detail | device) 链式追加
AppSettings：主题 / 实况窗 / 生物验证 / 自动批准 / 模型引擎 / Pro 权益 / 每日额度
McpTool：名称 / 权限 / 风险说明 / 开关
```

存储位置：

| 数据 | 位置 | 说明 |
| :--- | :--- | :--- |
| 设备证书、任务、审计 | `remoteagent.db`（RDB，S1） | 应用私有目录，卸载清除 |
| 设置、MCP 开关、卡片快照 | Preferences | 不含明文密钥 |
| BYOK Key | HUKS 密文 + Preferences 密文 | 不可导出 |
| 产物 / 截图 | `cacheDir/artifacts` | 用户主动保存/分享后导出 |
| 演示桌面截图 | `rawfile/demo/desktop_snap.png` | 仅演示引擎使用 |

## 5. 线程与调度

- 全部 UI 在主线程；Engine 使用 `setTimeout` / `setInterval` 驱动演示步骤（0.6–1.5s）。
- 每次任务/步骤开始都会自增 `runToken`，旧回调直接丢弃，避免急停或换任务后的“幽灵步骤”。
- 长日志限制 400 行、审计 500 条、任务历史 100 条，避免 RDB 与 ForEach 无界增长。
- 进入后台后停止高耗电长连接（当前无长连接）；真实守护进程接入后由 Push/实况窗唤醒。

## 6. 多端适配

- 断点：`sm < 600vp ≤ md < 840vp ≤ lg < 1440vp ≤ xl`，16vp 滞回，折叠屏反复开合不抖动。
- 手机：3 Tab + 底栏 + 134×5vp 小艺指示条；弹层用 bottom sheet。
- 平板/PC：侧栏导航（md 图标轨、lg/xl 展开）+ 居中内容宽度上限；派活页双栏（左步骤流/右实时日志）。
- 卡片：同一 `DispatchCard` 同时支持 2×2 与 2×4 尺寸。

## 7. 与真实守护进程的替换点

| 位置 | 演示实现 | 真实实现 |
| :--- | :--- | :--- |
| `AgentEngine.dispatch` | 本地规则选模板 + 生成步骤 | 发送 `plan.request`，等待 `plan.generated` |
| `AgentEngine.runStep` | `setTimeout(plannedMs)` | 消费 `step.progress` / `step.result` 帧 |
| `AgentEngine.createApproval` | 本地构造审批请求 | 来自 `risk.approval.request` 帧 |
| `LiveViewService.sync` | 已对接 Live View Kit | 不变 |
| `PairingService` | 演示载荷 / 扫码解析 | 校验二维码签名并完成 ECDH |
| 产物 | 本地生成 Markdown / 复制演示截图 | 下载分片并校验 SHA-256 |

协议字段见 [protocol.md](protocol.md)。
