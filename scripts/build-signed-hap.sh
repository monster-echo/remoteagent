#!/bin/bash
# RemoteAgent HAP 构建 + 手动签名模板。
# 用法:
#   BUILD_MODE=debug ./scripts/build-signed-hap.sh
#   BUILD_MODE=release ./scripts/build-signed-hap.sh
#
# 依赖:
#   - DevEco Studio（默认 /Applications/DevEco-Studio.app）
#   - .local/signing.env 中的证书变量（release 必填；debug 可走 DevEco 自动签名）
#   - hap-sign-tool.jar（DevEco SDK toolchains/lib）
set -euo pipefail

MODE="${BUILD_MODE:-debug}"
PROJ="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$PROJ/.local"
ENV_FILE="$DIR/signing.env"
OUT="$DIR/remoteagent-$MODE-signed.hap"

DEVECO_HOME="${DEVECO_HOME:-/Applications/DevEco-Studio.app/Contents}"
SIGN_TOOL="${HAP_SIGN_TOOL:-$DEVECO_HOME/sdk/default/openharmony/toolchains/lib/hap-sign-tool.jar}"

if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  set -a && source "$ENV_FILE" && set +a
fi

: "${HARMONY_KEYSTORE_P12:?缺少 HARMONY_KEYSTORE_P12（见 docs/build.md）}"
: "${HARMONY_KEYSTORE_PASSWORD:?缺少 HARMONY_KEYSTORE_PASSWORD}"
: "${HARMONY_KEY_ALIAS:?缺少 HARMONY_KEY_ALIAS}"
: "${HARMONY_KEY_PASSWORD:?缺少 HARMONY_KEY_PASSWORD}"
: "${HARMONY_CERTIFICATE_CER:?缺少 HARMONY_CERTIFICATE_CER}"
: "${HARMONY_PROFILE_P7B:?缺少 HARMONY_PROFILE_P7B}"

for f in "$HARMONY_KEYSTORE_P12" "$HARMONY_CERTIFICATE_CER" "$HARMONY_PROFILE_P7B" "$SIGN_TOOL"; do
  [ -f "$f" ] || { echo "❌ 文件不存在: $f"; exit 1; }
done

export DEVECO_SDK_HOME="$DEVECO_HOME/sdk"
export PATH="$DEVECO_HOME/tools/node/bin:$DEVECO_HOME/tools/hvigor/bin:$PATH"
export NODE_HOME="$DEVECO_HOME/tools/node"

cd "$PROJ"
hvigorw --mode module -p module=entry@default -p product=default -p buildMode="$MODE" \
  assembleHap --no-daemon

UNSIGNED=$(find "$PROJ/entry/build" -name '*-unsigned.hap' | head -1)
[ -n "$UNSIGNED" ] || { echo "❌ 未找到未签名 HAP"; exit 1; }

mkdir -p "$DIR"
java -jar "$SIGN_TOOL" sign-app \
  -mode localSign \
  -keyAlias "$HARMONY_KEY_ALIAS" \
  -keyPwd "$HARMONY_KEY_PASSWORD" \
  -appCertFile "$HARMONY_CERTIFICATE_CER" \
  -profileFile "$HARMONY_PROFILE_P7B" \
  -inFile "$UNSIGNED" \
  -outFile "$OUT" \
  -signAlg SHA256withECDSA \
  -keystoreFile "$HARMONY_KEYSTORE_P12" \
  -keystorePwd "$HARMONY_KEYSTORE_PASSWORD" \
  -compatibleVersion 20 \
  -signCode 1

echo "✅ [$MODE] 签名 HAP: $OUT ($(stat -f%z "$OUT") bytes)"
