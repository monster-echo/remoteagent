# 构建、签名与真机验收

## 1. 环境

| 工具 | 版本建议 | 说明 |
| :--- | :--- | :--- |
| DevEco Studio | 26.0.0 及以上 | 需包含 HarmonyOS 7 SDK（target 26） |
| HarmonyOS SDK | target 26 / compatible 20 | `build-profile.json5` 已配置 |
| Node.js | 18+ | DevEco 自带 `tools/node` 即可 |
| JDK | 17 | `hap-sign-tool.jar` 运行依赖 |
| hdc | 与设备系统匹配 | DevEco SDK `toolchains` 目录 |

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_SDK_HOME/default/openharmony/toolchains:$PATH"
```

若 SDK 不在默认路径，可在 DevEco 中 `File > Project Structure > SDK` 指定，或创建 `local.properties`。

## 2. 未签名构建

```bash
cd RemoteAgent
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug \
  assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`。

## 3. 签名

### 3.1 DevEco 自动签名（开发）

打开工程 → `File > Project Structure > Signing Configs` → 勾选自动签名 → 连接设备运行。
DevEco 会生成调试证书与 `.p7b`，可直接 `Run` 安装。

### 3.2 命令行签名（CI / 分发）

1. 在 AGC 创建应用，生成发布证书 `.cer`、私钥 `.p12` 与发布 Profile `.p7b`。
2. 准备 `.local/signing.env`（**不要提交仓库**）：

```bash
HARMONY_KEYSTORE_P12=/abs/path/release.p12
HARMONY_KEYSTORE_PASSWORD=xxxx
HARMONY_KEY_ALIAS=remoteagent
HARMONY_KEY_PASSWORD=xxxx
HARMONY_CERTIFICATE_CER=/abs/path/release.cer
HARMONY_PROFILE_P7B=/abs/path/release.p7b
```

3. 构建：

```bash
BUILD_MODE=release ./scripts/build-signed-hap.sh
# 产物 .local/remoteagent-release-signed.hap
```

**Debug 包**：脚本同样读取上面 6 个变量，只是把证书/Profile 换成 DevEco 自动签名生成的调试材料
（可在 DevEco `Project Structure > Signing Configs` 生成后导出）。也可以直接 `Run` 安装，不经过脚本。
若把 debug 材料另存为 `.local/signing.debug.env`，运行：

```bash
set -a && source .local/signing.debug.env && set +a
BUILD_MODE=debug ./scripts/build-signed-hap.sh
```

Debug Profile 需包含 `deviceId` 白名单（真机 UDID）；未加入的设备会安装失败。

注意：

- **未签名 HAP 直装必失败**（`install sign info inconsistent`）。
- Release Profile 的 HAP 通常不能 `hdc install`（`9568322`），需走应用市场或使用带调试证书的 debug Profile。
- 真机验收建议使用 debug 签名包；正式分发前用 release 包做一次 AGC 云测。

## 4. 安装与启动

```bash
hdc list targets
hdc -t 127.0.0.1:5561 install -r .local/remoteagent-debug-signed.hap
hdc -t 127.0.0.1:5561 shell "aa start -a EntryAbility -b tech.zhongbei.remoteagent"
# 截图（后缀必须是 .jpeg）
hdc -t 127.0.0.1:5561 shell "snapshot_display -f /data/local/tmp/ra.jpeg"
hdc -t 127.0.0.1:5561 file recv /data/local/tmp/ra.jpeg /tmp/ra.jpeg
```

控件定位：

```bash
hdc -t 127.0.0.1:5561 shell "uitest dumpLayout -p /data/local/tmp/layout.json"
hdc -t 127.0.0.1:5561 file recv /data/local/tmp/layout.json /tmp/layout.json
```

`bounds` 为物理 px；截图 px ÷ density = vp。图标占位以 `bounds` 为准，不靠目测。

## 5. 静态自检

改动 UI/资源/路由后运行：

```bash
python3 scripts/check-project.py
# 期望：结论：PASS
```

检查项：

- 所有 `$r('app.color/media/string.*')` 引用存在；
- 所有相对 import 指向真实文件；
- `main_pages.json` 中的每个页面都存在；
- 明暗色板 key 完全一致；
- module.json5 引用的 Ability / Form / Backup 源文件存在。

## 6. 平台能力配置

### 6.1 IAP（自动续期订阅）

在 AGC：

1. `应用内支付 > 订阅` 创建两个商品：
   - `remoteagent_pro_monthly`（¥24/月）
   - `remoteagent_pro_yearly`（¥138/年）
2. 商品类型选择“自动续期订阅”，与 `AppConstants.IAP_*` 保持一致。
3. 在 AppGallery Connect 配置订阅通知回调（服务端校验权益）。
4. 真机登录华为账号后可测试购买与“恢复购买”。

未配置商品或设备无华为支付时，Pro 页会明确提示“当前设备不支持/商品不可用”，不会伪造权益。

### 6.2 Live View Kit

- 需在 AGC 申请实况窗权益，并在应用元数据中声明场景。
- 未获权益时 `startLiveView` 返回 `1003500005`，应用自动降级为 App 内胶囊，不影响任务链路。
- 测试要点：派活后按 Home → 状态栏胶囊；高危挂起时琥珀态；完成后自动收起。

### 6.3 Scan Kit

- 默认扫码界面是系统安全选择器，无需申请相机权限。
- 模拟器可能没有扫码能力，配对页提供“使用演示配对码”走通流程。

### 6.4 Core Speech Kit

- 真机支持端侧中文识别；模拟器可能不支持，此时提示“请直接输入”，不会伪造转写。
- 首次点击麦克风会请求 `ohos.permission.MICROPHONE`。

### 6.5 User Authentication Kit

- `ohos.permission.ACCESS_BIOMETRIC` 通常由系统直接授予；首次高危审批会拉起系统生物认证控件，而不是普通权限弹窗。
- 未录入生物特征时自动退到锁屏密码；设备完全不支持时提示并允许手动确认（演示设备兜底）。
- 真机验收请验证：取消 / 失败 / 成功 / 超时四条路径。

### 6.6 服务卡片

- 添加桌面卡片：桌面长按 → 服务卡片 → 随手派 → 一键派活。
- 点击快捷胶囊会带 `menuCode=dispatch&templateId=clean|mail|build` 拉起主 Ability。
- 卡片数据来自 `WidgetPublisher` 写入的 Preferences 快照，主进程每次任务状态变化会推送更新。

## 7. 常见问题

| 现象 | 原因 | 处理 |
| :--- | :--- | :--- |
| 安装报 9568332 | HAP 未签名 / 签名不一致 | 使用 debug 签名包 |
| 安装报 9568322 | release profile 不可直装 | 走应用市场或 debug profile |
| Pro 页按钮灰 | IAP 不支持或商品未配置 | 检查 AGC 商品 ID 与设备华为服务 |
| 实况窗无反应 | 无实况窗权益 / 用户关闭开关 | 查看 hilog `RemoteLiveView`，应用内胶囊仍可用 |
| 语音提示不可用 | 模拟器无端侧语音服务 | 直接输入文字 |
| 扫码无结果 | 模拟器无相机 / 非随手派二维码 | 使用演示配对码 |
| 主题切换后启动页仍闪白 | 首帧主题读取失败 | 检查 Preferences 中 `settings_json` 是否损坏 |
| 首次启动无演示电脑 | 已执行过抹除 / 演示数据被吊销 | 派活空态点「恢复演示数据」 |

## 8. 发布前检查

- [ ] `AppScope/app.json5` 版本号、`versionCode`、图标与标签正确
- [ ] 隐私政策 / 用户协议 / 会员协议 / 个人信息清单 / 第三方共享清单为最新版本
- [ ] 协议中的运营者名称、注册地址、在线隐私政策 URL、ICP 备案号替换为真实资质（当前为占位）
- [ ] 首启隐私弹窗可拒绝退出，同意按钮独立、默认不勾选
- [ ] 权限最小化：麦克风与生物识别仅在触发场景申请
- [ ] Pro 页有「恢复购买」与《会员服务协议》
- [ ] 图标占位 ≥ 8vp（推荐 ≥12vp），所有 SVG 固定 16vp
- [ ] 深色模式全页面无白底/黑字错配
- [ ] 服务卡片 2×2 / 2×4 均不截断
- [ ] 平板/折叠屏断点无横向溢出
- [ ] 审计日志、抹除数据、导出备份可用
- [ ] 崩溃/日志中无明文 API Key、token 与文件路径
- [ ] 在不支持 HUKS 的环境下保存密钥应失败并提示，而不是写入可逆包装
