# RemoteAgent 工程记忆

适用 `RemoteAgent`（tech.zhongbei.remoteagent）。只记代码里看不出来、下次会再踩的经验。

## 构建 / 装机 / 截图

```bash
# 构建未签名 HAP（DevEco 自带 node + hvigor）
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_SDK_HOME/default/openharmony/toolchains:$PATH"
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon

# 签名（.local/signing.env）
BUILD_MODE=debug ./scripts/build-signed-hap.sh

hdc -t 127.0.0.1:5561 install -r .local/remoteagent-debug-signed.hap
hdc -t 127.0.0.1:5561 shell "aa start -a EntryAbility -b tech.zhongbei.remoteagent"
hdc -t 127.0.0.1:5561 shell "snapshot_display -f /data/local/tmp/ra.jpeg"   # 后缀必须 .jpeg
hdc -t 127.0.0.1:5561 file recv /data/local/tmp/ra.jpeg /tmp/ra.jpeg
```

- 未签名 HAP 直装报 `9568332`；release profile 直装报 `9568322`。验收一律用 debug 签名包。
- 控件定位用 `uitest dumpLayout -p /data/local/tmp/l.json`，`bounds` 是物理 px；截图 px ÷ density = vp，图标占位以 bounds 为准。
- 本机若 `/Applications/DevEco-Studio.app` 属于其他 macOS 用户且为 `700`，当前账号无法读取 SDK；请用有权限的账号构建，或把 SDK 路径改成自己可读的安装位置。不要把签名材料提交仓库。

## 静态检查

```bash
python3 scripts/check-project.py   # 必须 结论：PASS
```

会检查 `$r('app.*')` 资源、相对 import、main_pages、明暗色板 key、Ability 源文件与花括号配对。
**注意**：脚本对反引号正则较敏感，源码里避免在 replace 正则中直接写反引号（现改用 `\u0060`）。

## 架构约定（改动前必读）

- `AgentEngine` 只依赖 `AgentHost` 接口，**禁止 import AppStore**；所有落库/实况窗/卡片动作走 host 回调，否则会形成循环导入。
- 页面只读 `AppStore`，动作只调用 Store/Engine 公开方法；不要在页面里直接改 model 字段。
- 所有持久化实体必须同时有 `toSnapshot/fromSnapshot`，禁止直接 `JSON.stringify(@ObservedV2 实例)`。
- 新增 UI 可观察对象用 `@ObservedV2` + 字段 `@Trace`；嵌套数组元素也要是 `@ObservedV2`，否则步骤状态不刷新。
- 任务/步骤切换必须 `runToken += 1` 并清定时器，否则急停后旧 setTimeout 会继续改新任务。
- 审批必须绑定 `approvalId + taskId + stepId + commandHash`，并校验 `expiresAt`；不要只按 taskId 放行。
- 额度只在 `settings.modelProviderMode === 'official'` 时计数；BYOK/Ollama 不计。

## 设计 / 资源约定

- 色值与尺寸只用 `$r('app.color.*')` / 组件规格；除 widget 与极少数演示图外禁止硬编码颜色（check-project 会提示）。
- chevron / 返回键统一 `ic_chevron_{right,left}.svg` 16×16vp；不要用 `SymbolGlyph` 画 chevron（advance box 只有字号的 0.5 倍，会低于 8vp）。
- 单色 SVG 必须 `fill="#FFFFFF"` + 单路径/同色多路径，方便 `.fillColor(token)` 着色；不要给 SymbolGlyph 加宽高缩框。
- Sheet 内容超过屏高时优先加 `Scroll` 或抬高 `sheetHeight`；实况窗胶囊、任务流卡片状态点固定 6vp。
- 任务日志/审计用 monospace；日志颜色靠 6vp 状态点表达，正文用 `text_secondary`，避免彩色正文。

## 系统能力降级

- Live View Kit：未申请权益时 `startLiveView` 失败，`LiveViewService.unavailable=true`，App 内胶囊照常；不要把它当失败弹窗。
- UserAuth：模拟器无生物特征；`ApprovalSheet` 会提示后允许手动确认并写审计。真机必须验证取消/失败/成功/超时。
- Core Speech：模拟器可能不支持；只提示“请直接输入”，**不要伪造转写结果**。
- Scan Kit：模拟器可能无相机；保留「使用演示配对码」入口。
- IAP：AGC 未配置商品/设备无华为支付时按钮置灰并说明，不要本地伪造 Pro 权益。
- HUKS：不具备 HUKS 时 `CryptoVault.encrypt` 返回空串，调用方必须提示失败；绝不写 `b64:` 等可逆回退。真机必须验证 HUKS 加解密往返。

## 演示数据

- 首次同意隐私后自动灌入 3 台演示设备 + 1 条已完成任务；`settings.demoSeeded` 防止重复灌入。
- 首次真实扫码配对会自动清掉演示占位，避免免费版额度被占满。
- 「抹除全部数据」后 `demoSeeded=true`，不会自动回灌；空态/设置里可手动「恢复演示数据」。
- 演示截图在 `resources/rawfile/demo/desktop_snap.png`；替换时保持 16:10、<=200KB。

## 发布前

- AGC 创建 `remoteagent_pro_monthly` / `remoteagent_pro_yearly` 自动续期订阅；更新隐私/协议版本号。
- 实况窗权益、Intents Kit 意图、Push 桥接、Windows/macOS 守护进程安装包均属于独立交付物，不在本 HAP 内。
- 原 `需求与设计文档.md` 与 `prototype.html` 是产品基准，改 UI 先对照 `docs/design-audit.md`。

## 本轮实测坑（2026-11-28）

- `@BuilderParam` 必须用尾随闭包传入：`TabHeader({...}) { this.devicePill() }`。不要写 `trailing: this.devicePill` 或 `GroupCard({ content: this.membershipRows })`，否则 builder 执行时 `this` 丢失，启动即崩（`undefined is not callable` / `Cannot read property ... of undefined`）。
- 自定义组件 `@Param` 不能叫 `size` / `enabled`，会和 `CustomComponent` 属性冲突；本工程已改 `markSize` / `dotSize` / `isEnabled`。
- 页面内容不足一屏时 `Scroll` 默认垂直居中，统一加 `.align(Alignment.Top)`。
