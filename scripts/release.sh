#!/usr/bin/env bash
# Build a signed release locally: build → package → sign → zip → SHA-256 → update Casks/michop.rb.
# Nothing is uploaded. The publish commands are printed at the end for you to run yourself.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source "$ROOT/version.env"
VERSION=${MARKETING_VERSION:?version.env 缺 MARKETING_VERSION}
APP_NAME=${APP_NAME:-MicHop}

swift build -c release
swift test
"$ROOT/scripts/package_app.sh" release
"$ROOT/scripts/sign.sh" "$ROOT/$APP_NAME.app"

mkdir -p "$ROOT/build"
ZIP_NAME="$APP_NAME-v$VERSION-macos-arm64.zip"
ZIP="$ROOT/build/$ZIP_NAME"
rm -f "$ZIP" "$ZIP.sha256"
ditto -c -k --sequesterRsrc --keepParent "$ROOT/$APP_NAME.app" "$ZIP"
(cd "$ROOT/build" && shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256")
SHA=$(awk '{print $1}' "$ZIP.sha256")

CASK="$ROOT/Casks/michop.rb"
sed -i '' -E \
  -e "s/^  version \"[^\"]*\"/  version \"$VERSION\"/" \
  -e "s/^  sha256 \"[0-9a-f]{64}\"/  sha256 \"$SHA\"/" \
  "$CASK"
grep -q "version \"$VERSION\"" "$CASK" && grep -q "sha256 \"$SHA\"" "$CASK" || {
  echo "更新 $CASK 失敗" >&2
  exit 1
}

cat <<DONE

完成（只在本機，未上傳）：
  $ZIP
  $ZIP.sha256
  SHA-256 $SHA
  已更新 Casks/michop.rb → $VERSION

要發佈時自己執行：
  gh release create v$VERSION "$ZIP" "$ZIP.sha256" --title "v$VERSION" --notes-file <說明檔>
  然後把 Casks/michop.rb 複製到 lp250isme/homebrew-tap（見 docs/homebrew-tap.md）
DONE
