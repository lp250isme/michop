#!/usr/bin/env bash
# MicHop installer. Safe to run again: it upgrades or reinstalls in place.
#   curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash
set -euo pipefail

REPO="lp250isme/michop"
APP="/Applications/MicHop.app"
BLACKHOLE_DRIVER="/Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver"

say() { printf '==> %s\n' "$*"; }
die() { printf '錯誤：%s\n' "$*" >&2; exit 1; }

# 1. Platform
[[ "$(uname -s)" == "Darwin" ]] || die "MicHop 只支援 macOS"
[[ "$(uname -m)" == "arm64" ]] || die "MicHop 只支援 Apple Silicon（arm64）Mac"
MACOS_MAJOR=$(sw_vers -productVersion | cut -d. -f1)
(( MACOS_MAJOR >= 14 )) || die "需要 macOS 14 以上，這台是 $(sw_vers -productVersion)"

# 2. BlackHole 2ch
if [[ -d "$BLACKHOLE_DRIVER" ]]; then
  say "BlackHole 2ch 已安裝，跳過"
elif command -v brew >/dev/null 2>&1; then
  say "用 Homebrew 安裝 BlackHole 2ch（會要求輸入密碼）"
  brew install --cask blackhole-2ch
  say "重新載入 CoreAudio，讓 BlackHole 立即生效"
  sudo killall coreaudiod || true
  echo "    提醒：若「系統設定 → 聲音 → 輸入」被切成 BlackHole 2ch，請改回原本的麥克風。"
else
  echo "    找不到 Homebrew。請到 BlackHole 官方下載頁安裝 BlackHole 2ch："
  echo "    https://existential.audio/blackhole/"
  echo "    MicHop 先照常安裝，裝好 BlackHole 後重開 MicHop 即可。"
fi

# 3. Download the latest release and verify SHA-256
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

say "查詢最新版本"
RELEASE_JSON=$(curl -fsSL -H "Accept: application/vnd.github+json" "https://api.github.com/repos/$REPO/releases/latest") \
  || die "無法連到 GitHub Releases"
ZIP_URL=$(printf '%s\n' "$RELEASE_JSON" \
  | grep -oE '"browser_download_url": *"[^"]*/MicHop-v[^"/]*-macos-arm64\.zip"' \
  | head -n1 | sed -E 's/.*"(https[^"]+)"$/\1/' || true)
[[ -n "$ZIP_URL" ]] || die "最新 release 裡找不到 MicHop-v*-macos-arm64.zip"
ZIP_NAME=${ZIP_URL##*/}

say "下載 $ZIP_NAME"
curl -fL --progress-bar -o "$TMP/$ZIP_NAME" "$ZIP_URL"
curl -fsSL -o "$TMP/$ZIP_NAME.sha256" "$ZIP_URL.sha256" || die "下載 .sha256 失敗，為安全起見停止安裝"

EXPECTED=$(awk 'NR==1 {print tolower($1)}' "$TMP/$ZIP_NAME.sha256")
ACTUAL=$(shasum -a 256 "$TMP/$ZIP_NAME" | awk '{print $1}')
[[ "$EXPECTED" =~ ^[0-9a-f]{64}$ ]] || die ".sha256 格式不正確"
[[ "$EXPECTED" == "$ACTUAL" ]] || die "SHA-256 不符（預期 ${EXPECTED}，實際 ${ACTUAL}），已停止安裝"
say "SHA-256 驗證通過"

ditto -x -k "$TMP/$ZIP_NAME" "$TMP/unzipped"
[[ -x "$TMP/unzipped/MicHop.app/Contents/MacOS/MicHop" ]] || die "壓縮檔裡沒有 MicHop.app"

# 4. Install (quit running copies first; the old MicBridge would fight over the same UDP port)
for name in MicHop MicBridge; do
  if pgrep -x "$name" >/dev/null 2>&1; then
    say "結束執行中的 $name"
    osascript -e "quit app \"$name\"" >/dev/null 2>&1 || pkill -x "$name" || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x "$name" >/dev/null 2>&1 || break; sleep 0.5; done
  fi
done

SUDO=""
[[ -w /Applications ]] || SUDO="sudo"
say "安裝到 $APP"
$SUDO rm -rf "$APP"
$SUDO ditto "$TMP/unzipped/MicHop.app" "$APP"
$SUDO xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

say "打開 MicHop"
open "$APP"

# Old MicBridge may be a login item: left in place it relaunches at next login and fights MicHop for UDP 48200.
if [[ -d /Applications/MicBridge.app ]]; then
  TRASHED="$HOME/.Trash/MicBridge-$(date +%Y%m%d-%H%M%S).app"
  say "把舊版 MicBridge.app 移到垃圾桶（避免它登入時自動啟動、和 MicHop 搶連接埠）"
  $SUDO mv /Applications/MicBridge.app "$TRASHED"
  echo "    需要還原：mv \"${TRASHED}\" /Applications/MicBridge.app"
  echo "    舊設定 ~/.config/mic-bridge/config.json 會自動複製到 ~/.config/michop/，原檔保留。"
fi

echo
echo "完成。兩台 Mac 都要裝同一版，並在語音輸入 App（如 Typeless）選 BlackHole 2ch。"
