#!/usr/bin/env bash
# Sign MicHop.app with the fixed self-signed identity "MicHop Self-Signed".
# A stable identity keeps the app's code requirement the same across updates,
# so macOS does not ask for microphone permission again after every release.
#
# Usage: scripts/sign.sh [path/to/MicHop.app]
#   KEYCHAIN=/path/to.keychain-db scripts/sign.sh   # optional: look in one keychain only
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
APP=${1:-"$ROOT/MicHop.app"}
IDENTITY="MicHop Self-Signed"
KEYCHAIN=${KEYCHAIN:-}
KC_ARGS=()
[[ -n "$KEYCHAIN" ]] && KC_ARGS=(--keychain "$KEYCHAIN")

if [[ ! -d "$APP" ]]; then
  echo "找不到 ${APP}，請先執行 scripts/package_app.sh" >&2
  exit 1
fi

# No -v: a self-signed root is "not trusted" by policy but still signs fine.
if ! security find-identity -p codesigning ${KEYCHAIN:+"$KEYCHAIN"} | grep -q "\"$IDENTITY\""; then
  cat >&2 <<HELP
鑰匙圈裡找不到程式碼簽署憑證「${IDENTITY}」。本腳本不會自動建立，請照下面步驟建一次（之後每次發版都用同一張）：

  1. 打開「鑰匙圈存取」（Keychain Access，在 /System/Library/CoreServices/Applications/ 或用 Spotlight 搜尋）。
  2. 選單列「鑰匙圈存取 → 憑證輔助程式 → 建立憑證…」。
  3. 名稱填：$IDENTITY
     識別類型：自簽根憑證（Self-Signed Root）
     憑證類型：程式碼簽署（Code Signing）
  4. 按「建立」→「繼續」→「完成」，憑證會存進「登入」鑰匙圈。
  5. 確認：security find-identity -p codesigning | grep "$IDENTITY"
  6. 重跑 scripts/sign.sh。第一次簽章時 macOS 會詢問 codesign 能否使用私鑰，按「永遠允許」。

注意：憑證與私鑰只在這台 Mac，請用鑰匙圈「輸出」備份成 .p12 收好；換一張憑證等於換一個 App 身分，使用者要重新授權麥克風。
HELP
  exit 2
fi

xattr -cr "$APP"
codesign --force --timestamp=none --sign "$IDENTITY" ${KC_ARGS[@]+"${KC_ARGS[@]}"} "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E "^(Identifier|Authority|Signature)="
echo "已用「${IDENTITY}」簽好 $APP"
