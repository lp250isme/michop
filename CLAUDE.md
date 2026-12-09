# MicHop

極輕量原生 Swift macOS 選單列工具：搭配 BlackHole 2ch，讓一支 USB 麥克風（預設 `BOYA CastMic G30`）在兩台 Mac 之間**雙向自動共享**，兩台電腦皆可持續使用原生 Typeless。舊名 MicBridge（v0.4.x 以前，GitHub repo 已改名 `lp250isme/michop`）。

## 結構

- `Sources/MicHopCore`：封包 v2 加密編解碼（`AudioPacket`、`PacketKey`、`PacketError`）、`ReplayWindow` 防重放、RingBuffer 抖動緩衝、裝置比對與角色判定、設定檔讀寫與舊設定遷移、Releases 版本比對（純邏輯，可 `swift test`）
- `Sources/MicHop`：CoreAudio AUHAL 擷取／播放（不改系統預設裝置）、`Network.framework` UDP 傳輸、SwiftUI 選單列 Popover UI、App 內更新
- `Sources/MicHopBench`：編解碼效能量測（v1 參考實作 vs v2），README「加密與效能」的數字由它產生
- 設定檔：`~/.config/michop/config.json`；舊路徑 `~/.config/mic-bridge/config.json` 只在新檔不存在時複製一次，原檔不動
- 腳本：`scripts/package_app.sh`（打包，ad-hoc 簽）、`scripts/sign.sh`（用鑰匙圈「MicHop Self-Signed」重簽）、`scripts/release.sh`（本機發版產物＋更新 `Casks/michop.rb`，不上傳）、根目錄 `install.sh`／`uninstall.sh`
- 文件：`docs/homebrew-tap.md`、`docs/virtual-mic-research.md`、`docs/launch.md`、`THIRD_PARTY_NOTICES.md`

## 鐵則

- 比對來源麥克風必過濾 `inputChannels > 0`（BOYA CastMic G30 會同時暴露同名 2ch 監聽輸出裝置）。
- 絕不修改 macOS 系統預設輸入／輸出裝置；所有 AUHAL 皆明確綁定 `AudioDeviceID`。
- 不使用 `repeatForever` 動畫；電平條只在 Popover 開啟時以 12 Hz 更新，關閉時零 WindowServer 重繪。
- 封包協定：nonce＝`sessionID || sequence`，同一把金鑰下絕不可重複——`sessionID` 每次啟動隨機、`sequence` 只增不減，改動傳送端時守住這條。`ReplayWindow` 只能餵「已通過 AEAD 驗證」的封包。改封包格式就升 `AudioPacket.version`，舊版要回 `PacketError.peerTooOld`，不可崩潰。
- 簽章：沒有付費 Developer 帳號，不能依賴 Developer ID／公證。發版一律用 `scripts/sign.sh` 的固定自簽憑證；App 內更新**不可**再 ad-hoc 重簽（會換掉身分、讓使用者重授麥克風）。
- 授權：本專案 MIT；BlackHole 是 GPL-3.0，只能參考做法，不可複製程式碼（見 `THIRD_PARTY_NOTICES.md`）。
- shell 腳本裡的變數緊貼全形字時一律寫 `${VAR}`（C locale 下 `$VAR，` 會被當成變數名而 `set -u` 崩潰）。

## 測試

```bash
swift build && swift test
bash -n install.sh uninstall.sh scripts/*.sh
```

測試位於 `Tests/MicHopTests/MicHopCoreTests.swift`，涵蓋 v2 加解密與竄改／錯誤金鑰／版本不符、`ReplayWindow`、增益上限、設定檔遷移、`AudioRingBuffer`、`AudioDeviceMatcher`、更新版本比對。

效能量測：`swift run -c release MicHopBench`（單一 codec 量 RSS：`.build/release/MicHopBench v1|v2`）。

## 建置與發版

```bash
scripts/package_app.sh            # 開發用，輸出 MicHop.app（ad-hoc）
scripts/release.sh                # 正式產物：build/MicHop-v<ver>-macos-arm64.zip(.sha256)，需鑰匙圈有「MicHop Self-Signed」
```

上傳 release 與同步 Homebrew tap 的步驟見 `docs/homebrew-tap.md`。
