# mic-bridge

極輕量原生 Swift macOS 選單列工具：搭配 BlackHole 2ch，讓一支 USB 麥克風（預設 `BOYA CastMic G30`）在兩台 Mac 之間**雙向自動共享**，兩台電腦皆可持續使用原生 Typeless。

## 結構

- `Sources/MicBridgeCore`：封包編解碼與 SHA-256 驗證、RingBuffer 抖動緩衝、裝置比對與角色判定、設定檔讀寫（純邏輯，可 `swift test`）
- `Sources/MicBridge`：CoreAudio AUHAL 擷取／播放（不改系統預設裝置）、`Network.framework` UDP 傳輸、SwiftUI 選單列 Popover UI
- 設定檔：`~/.config/mic-bridge/config.json`
- 打包：`Scripts/package_app.sh`（輸出 `MicBridge.app`，含 `LSUIElement` 與 `NSMicrophoneUsageDescription`）

## 鐵則

- 比對來源麥克風必過濾 `inputChannels > 0`（BOYA CastMic G30 會同時暴露同名 2ch 監聽輸出裝置）。
- 絕不修改 macOS 系統預設輸入／輸出裝置；所有 AUHAL 皆明確綁定 `AudioDeviceID`。
- 不使用 `repeatForever` 動畫；電平條只在 Popover 開啟時以 12 Hz 更新，關閉時零 WindowServer 重繪。

## 測試

```bash
swift test
```

測試位於 `Tests/MicBridgeTests/MicBridgeCoreTests.swift`，涵蓋 `AudioPacket`、`AudioRingBuffer`、`AudioDeviceMatcher`。

## 建置與安裝

```bash
chmod +x Scripts/package_app.sh
Scripts/package_app.sh
cp -R MicBridge.app /Applications/
open /Applications/MicBridge.app
```
