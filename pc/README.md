# RemoteAgent Connect（电脑端）

电脑端不是独立守护进程，而是 **DeepSeek Harness 的 Host 插件**。它让手机在真实 DSH 工作区中创建会话、接收工具事件，并把高危命令审批转到手机。

## 安装

1. 安装最新版 **DeepSeek Harness**（macOS / Windows）。
2. 解压 `RemoteAgent-Connect-1.0.0.zip`。
3. 运行 `install-macos.command`（macOS）或 `powershell -ExecutionPolicy Bypass -File install-windows.ps1`（Windows）。
4. 打开 DSH：**Settings → Plugins → Add plugin**，选择脚本输出的目录。
5. 启用「随手派 RemoteAgent」。插件会自动打开 `http://127.0.0.1:47821/`，显示 6 位配对码和二维码。
6. 手机 App 扫码；首次配对后电脑端会记住设备令牌，之后 DSH 启动自动连接中继。

> 从网络下载的 `.command` 若被 Gatekeeper 拦住，右键 → 打开；或手动把 `dsh-remoteagent` 目录复制到任意稳定路径，在 DSH 中添加该目录。

## 卸载

在 DSH Plugins 中禁用/移除插件，再删除 `~/Library/Application Support/RemoteAgent`（macOS）或 `%LOCALAPPDATA%\RemoteAgent`（Windows）。

## 故障排查

- 控制台打不开：检查 47821 端口；日志在 `~/.dsh/remoteagent/bridge.log`。
- 手机显示“中继连接失败”：检查电脑能否访问 `https://ali.rwecho.top/agent/health`。
- 配对码过期：控制台点「刷新配对码」。
- 解除绑定后手机必须重新扫码。

## 开发安装

在 DSH 插件管理器中直接 `install_bundle` 本目录；或复制到 profile 后使用 **Add plugin**。不要手工改 profile 的 `cordis.patch.yml`。
