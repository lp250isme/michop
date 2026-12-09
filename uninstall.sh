#!/usr/bin/env bash
# Remove /Applications/MicHop.app. Settings and BlackHole are left alone; the commands to remove them are printed.
#   curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/uninstall.sh | bash
set -euo pipefail

APP="/Applications/MicHop.app"

if pgrep -x MicHop >/dev/null 2>&1; then
  echo "==> 結束 MicHop"
  osascript -e 'quit app "MicHop"' >/dev/null 2>&1 || pkill -x MicHop || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x MicHop >/dev/null 2>&1 || break; sleep 0.5; done
fi

if [[ -d "$APP" ]]; then
  SUDO=""
  [[ -w /Applications ]] || SUDO="sudo"
  echo "==> 移除 $APP"
  $SUDO rm -rf "$APP"
else
  echo "==> $APP 不存在，跳過"
fi

cat <<'HINT'

已移除 App。下列項目沒有自動刪除，需要的話自己執行：

  # 設定檔（含共用金鑰）
  rm -rf ~/.config/michop
  rm -rf ~/.config/mic-bridge          # 舊版 MicBridge 的設定
  defaults delete me.kv.michop 2>/dev/null

  # 重設麥克風權限紀錄
  tccutil reset Microphone me.kv.michop

  # BlackHole 2ch（其他 App 可能也在用，確認後再刪）
  brew uninstall --cask blackhole-2ch && sudo killall coreaudiod
  # 非 Homebrew 安裝：sudo rm -rf /Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver && sudo killall coreaudiod
HINT
