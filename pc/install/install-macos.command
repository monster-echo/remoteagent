#!/bin/bash
# RemoteAgent Connect for DeepSeek Harness — macOS helper.
# It copies the plugin bundle to a stable location and opens DSH. Installing the
# bundle itself is a deliberate step in DSH's Plugin manager (it owns the profile).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../dsh-remoteagent"
DEST="$HOME/Library/Application Support/RemoteAgent/dsh-remoteagent"
mkdir -p "$(dirname "$DEST")"
rm -rf "$DEST"
cp -R "$SRC" "$DEST"
echo ""
echo "✅ 插件文件已放到：$DEST"
echo ""
echo "接下来（只需一次）："
echo "1. 打开 DeepSeek Harness"
echo "2. Settings / 设置 → Plugins / 插件 → Add plugin / 添加插件"
echo "3. 选择目录：$DEST"
echo "4. 启用「随手派 RemoteAgent」"
echo ""
echo "启用后会自动打开 http://127.0.0.1:47821/ 显示配对二维码。"
read -r -p "按回车打开 DeepSeek Harness…" _
open -a "DeepSeek Harness" 2>/dev/null || open -a "DeepSeek" 2>/dev/null || true
