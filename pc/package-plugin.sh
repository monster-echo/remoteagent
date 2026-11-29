#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/../release"
mkdir -p "$OUT"
ZIP="$OUT/RemoteAgent-Connect-1.0.0.zip"
rm -f "$ZIP"
cd "$ROOT"
zip -rq "$ZIP" dsh-remoteagent install README.md -x '*.DS_Store'
echo "✅ $ZIP"
