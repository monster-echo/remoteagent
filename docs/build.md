# 构建、安装与上架

## 1. 环境

| 工具 | 版本 | 说明 |
| --- | --- | --- |
| DevEco Studio | 6.1.1+ | 项目实际验证版本；含 HarmonyOS 6.1.1 SDK |
| HarmonyOS SDK | API 24 | 项目 target 6.1.1(24)，compatible 6.0.0(20) |
| Node.js | 18+ | DevEco 自带 `tools/node` |
| DeepSeek Harness | 0.2.2+ | 电脑端；安装 RemoteAgent 插件 |
| Docker/Caddy | — | 只有自部署中继时需要 |

```bash
export DEVECO_SDK_HOME="/Applications/DevEco-Studio.app/Contents/sdk"
export DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$DEVECO_SDK_HOME/default/openharmony/toolchains:$PATH"
```

## 2. 手机端构建

```bash
# 未签名 HAP（模拟器验证可用 bm install；真机正式安装需要签名）
hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug \
  assembleHap --no-daemon

# 静态一致性
python3 scripts/check-project.py

# 模拟器
hdc list targets
hdc -t 127.0.0.1:5555 install -r entry/build/default/outputs/default/entry-default-unsigned.hap
hdc -t 127.0.0.1:5555 shell "aa start -a EntryAbility -b tech.zhongbei.remoteagent"
```

> 模拟器允许 `bm install` 未签名 HAP 是本机测试捷径，不代表应用市场允许未签名包。正式分发必须使用 AGC 发布证书和 release Profile。

### 签名

1. 在 AGC 创建应用 `tech.zhongbei.remoteagent`。
2. 创建发布证书/Profile，把 `.p12`、`.cer`、`.p7b` 放在 `.local/`（不要提交）。
3. 写 `.local/signing.env`：

```bash
HARMONY_KEYSTORE_P12=/abs/path/release.p12
HARMONY_KEYSTORE_PASSWORD=...
HARMONY_KEY_ALIAS=...
HARMONY_KEY_PASSWORD=...
HARMONY_CERTIFICATE_CER=/abs/path/release.cer
HARMONY_PROFILE_P7B=/abs/path/release.p7b
```

4. 运行 `BUILD_MODE=release ./scripts/build-signed-hap.sh`。
5. 用 AppGallery Connect 上传 release HAP；完成应用信息、隐私标签、截图、分级、软件著作权/ICP 等审核材料。

**当前仓库不包含签名材料**，所以不能在无 AGC 凭据的环境生成可上架 HAP。

## 3. 电脑端插件

```bash
# 语法检查
node --check pc/dsh-remoteagent/index.js

# 打包给用户
pc/package-plugin.sh
# → release/RemoteAgent-Connect-1.0.0.zip
```

安装方式：

- 用户在 DSH **Settings → Plugins → Add plugin** 选择 `install-macos.command` 输出的目录；或
- 开发者在当前 DSH 中使用插件管理器 `install_bundle` 指向 `pc/dsh-remoteagent`。

更新插件后：在 DSH Plugins 里禁用再启用（或重启 DSH），HMR 不保证刷新 Host 代码。

### 插件验证

```bash
curl -s http://127.0.0.1:47821/api/status
# relayOnline / controllerOnline / pairCode
tail -n 50 ~/.dsh/remoteagent/bridge.log
```

首次启动会自动打开控制台；若没有，手动打开 `http://127.0.0.1:47821/`。

## 4. 中继

```bash
cd server/relay
docker build -t remoteagent-relay .
docker run -d --name remoteagent-relay --restart unless-stopped \
  -p 127.0.0.1:8787:8787 \
  -e RELAY_SECRET="$(openssl rand -hex 32)" \
  -e PUBLIC_URL="https://ali.rwecho.top" \
  remoteagent-relay
python3 test_relay.py
```

Caddy 终止 TLS，只反代 `/agent/*`。必须保留 `Upgrade`/`Connection`/`Authorization`。不要改写 `Sec-WebSocket-Protocol`。

当前公网入口：`https://ali.rwecho.top/agent/health`。

## 5. 端到端验收清单

- [ ] HAP `BUILD SUCCESSFUL`；`check-project.py` PASS。
- [ ] 模拟器/真机安装、启动无崩溃。
- [ ] 电脑插件 `bridge.log` 显示 `中继已连接`。
- [ ] 手机扫码配对成功；控制台显示 `手机已连接`。
- [ ] 工作台显示电脑真实 Workspace；切换工作区生效。
- [ ] 派发一个只读任务；手机出现步骤，最终完成。
- [ ] 派发含 `rm -f` 的任务；手机出现安全审批；批准后完成，拒绝后 DSH 收到失败结果。
- [ ] 点击急停；DSH turn 被取消，手机显示中断。
- [ ] 手机重启后设备保留、自动重连；电脑 DSH 重启后自动重连。
- [ ] 自动化：DSH 创建任务 → 手机显示；暂停/运行；删除后消失。
- [ ] 断网/中继重启：双方指数退避重连；不产生假任务。
- [ ] 弱网/高延迟下心跳与 RTT 展示正常。

## 6. AppGallery 上架注意

- 隐私政策、用户协议、SDK 清单、权限说明必须与真实行为一致（不要声称未实现的 Push/云端存储）。
- `ACCESS_BIOMETRIC` 用于高危审批；麦克风仅语音输入；网络用于中继。
- 首次启动不再加载演示数据；必须显示配对引导。
- 会员订阅需要 AGC 配置 `remoteagent_pro_monthly`/`remoteagent_pro_yearly`，并在服务端校验 JWS/订阅通知。
- 手机与电脑端是配套服务：商店描述需明确电脑端安装 DeepSeek Harness 插件；审核员需要可复现的配对说明或体验视频。
- 电脑端安装包（zip/脚本）不能包含签名材料或用户 token；二维码中的 pairing secret 属于一次性密钥。

## 7. 已知未验证

- 真实相机扫码（模拟器无相机）；当前已验证“粘贴配对链接”路径。
- Windows 电脑端脚本实机运行。
- AppGallery 审核与正式签名 HAP。
- 多区域 relay 与大规模压测。
