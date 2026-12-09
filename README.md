<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="MicBridge icon" />
</p>

<h1 align="center">MicBridge</h1>

<p align="center">
  <a href="#english">English</a> | <a href="#繁體中文">繁體中文</a>
</p>

<p align="center">
  Bidirectionally share one USB microphone between two Macs over LAN or Tailscale — lightweight native Swift menu bar app.
</p>

---

<a id="english"></a>

## English

**MicBridge** is a lightweight native macOS menu bar utility built in Swift. Paired with [BlackHole 2ch](https://existential.audio/blackhole/), it lets two Macs on the same LAN or Tailscale network **automatically share a single USB microphone in either direction**—no USB switch, no replugging cables, and no heavy audio workstation apps.

Designed for voice-to-text workflows like **Typeless**, **Superwhisper**, **MacWhisper**, or conferencing apps where both Macs need instant, reliable access to whichever machine currently has your USB mic plugged in.

### Why MicBridge?

- **Automatic Bidirectional Switching**: Monitors CoreAudio hot-plug events. Whichever Mac currently has your USB microphone attached automatically becomes the **Sender** (feeding both its own local BlackHole 2ch and the peer Mac over UDP); the other Mac automatically becomes the **Receiver**. Move the mic to the other Mac and both sides swap roles in ~1 second.
- **Never Hijacks System Audio**: Uses explicit CoreAudio HAL AudioUnits (`AUHAL`) bound directly to device IDs—your macOS system default input/output devices are never modified.
- **Ultra-Lightweight**: Native Swift + `Network.framework` UDP (~1.5% CPU, ~40–70 MB RAM). Streams 48 kHz 16-bit mono PCM (~96 KB/s, 10 ms frames) with automatic resampling and a 20 ms jitter ring buffer. The live level meter only updates while the menu bar popover is open.
- **Authenticated Local/Tailscale Transport**: Every UDP packet carries a 4-byte SHA-256 authentication tag derived from your shared secret.
- **Zero-Friction Onboarding**: Prompts to enable Launch at Login on first run, auto-opens settings when unconfigured, and lets you pick your microphone from a detected devices dropdown.
- **Built-In Gain Boost & Soft Limiter**: Boost distant desk microphones up to `+24 dB` directly from the menu bar popover, with a soft-knee limiter to prevent harsh clipping on both Macs.

### Requirements

- Two Macs running **macOS 14.0 (Sonoma) or later** (Apple Silicon)
- Both Macs connected over the same **LAN** or **Tailscale** network
- [BlackHole 2ch](https://existential.audio/blackhole/) installed on both Macs

### Installation (Both Macs)

#### 1. Install BlackHole 2ch

```bash
brew install --cask blackhole-2ch && sudo killall coreaudiod
```

> **Tip**: Installing BlackHole may cause macOS to temporarily switch your system default input to `BlackHole 2ch`. Open **System Settings → Sound → Input** and switch it back to your normal microphone (especially on a laptop you take away from your desk).

#### 2. Install MicBridge.app

**Option A — Download Release (Recommended)**
1. Download `MicBridge-v0.2.0-macos-arm64.zip` from [GitHub Releases](https://github.com/lp250isme/mic-bridge/releases/latest).
2. Unzip and drag `MicBridge.app` into `/Applications`.
3. Because the app is ad-hoc signed (no Apple Developer notarization), remove the quarantine flag once:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MicBridge.app
   open /Applications/MicBridge.app
   ```

**Option B — Build from Source**
```bash
git clone https://github.com/lp250isme/mic-bridge.git
cd mic-bridge
Scripts/package_app.sh
cp -R MicBridge.app /Applications/
open /Applications/MicBridge.app
```

#### 3. Pair Both Macs

1. On first launch, MicBridge asks if you want to **enable Launch at Login** and prompts for **Microphone** permission—click Allow.
2. Click the **MicBridge** icon in the menu bar → expand **連線與裝置設定** (Connection & Device Settings):
   - **Peer IP / Host**: Enter the other Mac's LAN or Tailscale IP (e.g., `100.64.0.2`).
   - **Shared Secret**: Copy the auto-generated secret from Mac A and paste the exact same secret into Mac B.
   - **Source Mic Keyword**: Pick your USB microphone from the **偵測到的麥克風** dropdown (or enter a keyword like `BOYA`, `Shure`, `Yeti`).
   - **Virtual Device Keyword**: Leave as `BlackHole 2ch`.
   - Click **套用並儲存** (Save & Apply).
3. In **Typeless** (or your dictation/call app) on **both Macs**, set the microphone input to **BlackHole 2ch**.

### Troubleshooting

- **App says "damaged" or blocked by Gatekeeper**: Run `xattr -dr com.apple.quarantine /Applications/MicBridge.app`.
- **Sender level meter stays at `-60 dB`**: Check **System Settings → Privacy & Security → Microphone** and ensure `MicBridge` is enabled, then click **重新掃描** (Rescan).
- **Peer shows "等待中" (Waiting)**: Verify both Macs have the exact same **Shared Secret**, same **UDP Port** (`48200`), and can reach each other (`ping <peer-ip>`). Make sure macOS Firewall allows incoming UDP connections for `MicBridge`.
- **Installed BlackHole while MicBridge was already running**: Quit and reopen `MicBridge.app` after `sudo killall coreaudiod`.

### Development & Tests

```bash
swift test
Scripts/package_app.sh
```

Configuration is stored locally at `~/.config/mic-bridge/config.json`.

---

<a id="繁體中文"></a>

## 繁體中文

**MicBridge** 是一支用原生 Swift 寫的極輕量 macOS 選單列小工具。搭配 [BlackHole 2ch](https://existential.audio/blackhole/)，讓同一張桌上的兩台 Mac 透過區網或 Tailscale **雙向自動共享一支 USB 麥克風**——不需要買硬體切換器、不用拔線，也免去笨重的音訊工作站軟體。

特別適合 **Typeless**、**Superwhisper**、**MacWhisper** 或視訊會議等場景：不管麥克風現在插在哪一台 Mac，兩台都能隨時收音、互不干擾。

### 特色

- **雙向自動切換角色**：監聽 CoreAudio 熱插拔事件。麥克風目前插在哪一台，那台自動成為**發送端**（同時把聲音寫入本機 BlackHole 2ch 並透過 UDP 串流給另一台）；另一台自動成為**接收端**。拔起來插到另一台，約 1 秒內自動互換角色。
- **不綁架系統預設音訊**：直接用 CoreAudio `AUHAL` 明確綁定裝置 ID，絕不改動 macOS 系統預設輸入／輸出。
- **極輕量低延遲**：原生 Swift + `Network.framework` UDP（約 1.5% CPU、40–70 MB RAM）。統一轉為 48 kHz 16-bit 單聲道 PCM（每包 10 ms、頻寬約 96 KB/s），內建 20 ms 環形抖動緩衝；即時電平條只在點開選單列時更新，平常幾乎零耗電。
- **封包安全驗證**：每個 UDP 封包皆帶共用金鑰的 SHA-256 驗證碼。
- **開箱即用**：首次打開主動詢問是否開啟「登入時自動啟動」，未設定對端時自動展開設定區，並內建「偵測到的麥克風」下拉選單免手打裝置名。
- **內建軟體增益與防破音軟限幅**：麥克風放得離座位較遠時，可在選單列直接調整 `0 ~ +24 dB` 收音增益（附軟限幅器，防止大聲破音），兩台 Mac 同步受惠。

### 環境需求

- 兩台 **macOS 14.0 以上** 的 Mac（Apple Silicon）
- 兩台在同一個**區網**或 **Tailscale** 網路中
- 兩台皆安裝 [BlackHole 2ch](https://existential.audio/blackhole/)

### 安裝與設定（兩台 Mac 都要做）

#### 1. 安裝 BlackHole 2ch

```bash
brew install --cask blackhole-2ch && sudo killall coreaudiod
```

> **提醒**：裝完 BlackHole 後，macOS 可能會把系統預設麥克風跳成 `BlackHole 2ch`。請到「**系統設定 → 聲音 → 輸入**」改回原本的麥克風（特別是會帶出門的 MacBook），只要在 Typeless 裡單獨指定 `BlackHole 2ch` 就好。

#### 2. 安裝 MicBridge.app

**方式 A — 直接下載 Release（推薦）**
1. 到 [GitHub Releases](https://github.com/lp250isme/mic-bridge/releases/latest) 下載 `MicBridge-v0.2.0-macos-arm64.zip`。
2. 解壓縮後把 `MicBridge.app` 拖進 `/Applications`。
3. 因為是本機 ad-hoc 簽章（未經 Apple Developer 公證），首次啟動前請先移除隔離屬性：
   ```bash
   xattr -dr com.apple.quarantine /Applications/MicBridge.app
   open /Applications/MicBridge.app
   ```

**方式 B — 從原始碼編譯**
```bash
git clone https://github.com/lp250isme/mic-bridge.git
cd mic-bridge
Scripts/package_app.sh
cp -R MicBridge.app /Applications/
open /Applications/MicBridge.app
```

#### 3. 兩台配對

1. 首次打開會詢問是否「**開啟登入時自動啟動**」並請求**麥克風權限**，請點允許。
2. 點選單列的 **MicBridge** 圖示 → 展開 **連線與裝置設定**：
   - **對端 IP / Host**：填入另一台 Mac 的區網或 Tailscale IP（例如 `100.64.0.2`）。
   - **共用金鑰**：按「複製」把其中一台自動產生的金鑰貼到另一台（兩台需完全一致）。
   - **來源麥克風關鍵字**：直接點右側「**偵測到的麥克風**」選你的 USB 麥克風（或輸入關鍵字如 `BOYA`、`Shure`、`Yeti`）。
   - **虛擬通道關鍵字**：維持預設 `BlackHole 2ch`。
   - 按 **套用並儲存**。
3. 兩台的 **Typeless → Settings → Audio → Microphone**（或其他語音輸入／會議軟體）都選 **BlackHole 2ch**，即完成設定。

### 常見問題排查

- **打開顯示「已損毀」或無法驗證開發者**：執行 `xattr -dr com.apple.quarantine /Applications/MicBridge.app` 後重開。
- **發送端電平條一直停在 `-60 dB`**：確認「系統設定 → 隱私權與安全性 → 麥克風」已勾選 `MicBridge`，並按左下角「重新掃描」。
- **對端一直顯示「等待中」**：確認兩台**共用金鑰**與 **UDP Port（48200）** 完全一致、彼此 `ping` 得通，且 macOS 防火牆沒有擋掉 `MicBridge` 的傳入連線。
- **先開了 MicBridge 才裝 BlackHole**：執行 `sudo killall coreaudiod` 後，請把 `MicBridge` 結束並重開一次。

### 開發與測試

```bash
swift test
Scripts/package_app.sh
```

本機設定檔位於 `~/.config/mic-bridge/config.json`。

---

## License

[MIT](LICENSE)
