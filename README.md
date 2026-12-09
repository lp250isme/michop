<p align="center">
  <img src="assets/app-icon.png" width="128" height="128" alt="MicHop icon" />
</p>

<h1 align="center">MicHop</h1>

<p align="center">
  <b>One mic, two Macs. Plug it into either one, and both Macs can use it for voice typing.</b><br/>
  <b>一支麥克風、兩台 Mac，插在哪台都不用管，兩台都能語音輸入。</b>
</p>

<p align="center">
  <a href="#english">English</a> | <a href="#繁體中文">繁體中文</a>
</p>

---

<a id="english"></a>

## English

**One mic, two Macs. Plug it into either one, and both Macs can use it for voice typing.**

MicHop is a small native Swift menu bar app for macOS. It shares one USB microphone between two Macs over your LAN or Tailscale. The Mac that has the mic plugged in sends its audio to the other one, and both Macs see the mic as **BlackHole 2ch**. Move the cable and the two Macs swap roles in about a second.

### Demo

<!-- DEMO: replace this block with assets/demo.gif (≤ 8 MB, 15–25 s, 2× retina crop of both screens side by side). -->
> **Demo GIF coming soon.** Suggested storyboard:
> 1. Two Macs side by side, the USB mic plugged into the left one; the menu bar icons show "Sender" (left) and "Receiver" (right).
> 2. Speak into the mic: Typeless on the **right** Mac types the sentence while the left Mac's level meter moves.
> 3. Unplug the mic and plug it into the right Mac. Within about a second the icons swap.
> 4. Speak again: now the **left** Mac types, with no settings touched.
> 5. End card: `curl … install.sh | bash` and the repo link.

### Who it is for

- **Voice typing on two Macs**: Typeless, Superwhisper, MacWhisper, macOS Dictation, or any app that lets you pick a microphone.
- **A work Mac and a personal Mac on one desk**: one good USB mic serves both, with no USB switch and no re-plugging when you change machines.
- **Calls on either Mac**: Zoom, Meet or Teams on whichever Mac you are using at the moment.

### How it works

- **Automatic roles**: MicHop watches CoreAudio hot-plug events. The Mac with the mic is the **sender**: it feeds its own BlackHole 2ch and streams to the peer over UDP. The other Mac is the **receiver** and plays the stream into its BlackHole 2ch.
- **Your system audio stays put**: AUHAL units are bound to explicit device IDs, so MicHop never changes the macOS default input or output.
- **Light**: 48 kHz 16-bit mono in 10 ms packets (about 100 KB/s), a 20 ms jitter buffer, and a level meter that only redraws while the popover is open.
- **Encrypted**: ChaCha20-Poly1305 with an HKDF-derived key and replay protection (details below).
- **No account, no telemetry**: MicHop only talks to your other Mac (UDP) and to GitHub Releases (update checks and downloads).
- **No echo in remote desktop tools**: BlackHole output only plays while another app has the input open.
- **Gain boost up to +40 dB** (about 100×) with a soft limiter, for a mic that sits far from you.
- **Easy to keep running**: offers Launch at Login on first run, opens the settings when the app is not set up, and updates in one click with SHA-256 checks.

### Comparison

Checked on 2026-12-09. "Unknown" means the linked source does not say; nothing here is guessed.

| | Auto-switch when you move the mic | Both Macs at once | Minimum macOS | Encrypted | Extra driver | Price |
|---|---|---|---|---|---|---|
| **MicHop** | Yes ([how it works](#how-it-works)) | Yes | 14 | Yes, ChaCha20-Poly1305 ([details](#encryption--performance)) | BlackHole 2ch (free) | Free, MIT |
| [Telemic](https://telemic.app/) | Unknown ([site](https://telemic.app/)) | Unknown ([site](https://telemic.app/)) | 26 ([site](https://telemic.app/)) | Yes, QUIC/TLS 1.3 with certificate pinning ([GitHub](https://github.com/peakviber/telemic)) | Its own HAL virtual mic driver, admin password needed ([GitHub](https://github.com/peakviber/telemic)) | Free, MIT ([site](https://telemic.app/)) |
| [AudioHub](https://github.com/Tularity/AudioHub) | Unknown ([README](https://github.com/Tularity/AudioHub)) | Unknown ([wiki](https://github.com/Tularity/AudioHub/wiki)) | 11.0 ([wiki](https://github.com/Tularity/AudioHub/wiki)) | Unknown ([wiki](https://github.com/Tularity/AudioHub/wiki)) | None in "Driverless" mode; a separate driver in "Virtual" mode ([wiki](https://github.com/Tularity/AudioHub/wiki)) | Unknown; Apache-2.0 license ([README](https://github.com/Tularity/AudioHub)) |
| [VirtualHere](https://www.virtualhere.com/) | Unknown ([client](https://www.virtualhere.com/usb_client_software)) | No: one client per device ([VirtualHere forum reply](https://www.virtualhere.com/node/509)) | 12 ([client](https://www.virtualhere.com/usb_client_software)) | SSL supported ([client](https://www.virtualhere.com/usb_client_software)) | None, but the macOS client page says microphones and webcams do not work ([client](https://www.virtualhere.com/usb_client_software)) | US$49 one-time per server, client free ([purchase](https://www.virtualhere.com/purchase)) |
| USB switch (e.g. UGREEN 2-in/4-out) | No, manual button ([Amazon](https://www.amazon.com/UGREEN-Selector-Computers-Peripheral-Switcher/dp/B01N6GD9JO)) | No, the button gives all devices to one computer (inferred) ([eBay](https://www.ebay.com/itm/186836291616)) | Unknown | Not applicable (no network) | None | About US$25–30 at third-party sellers, varies ([eBay](https://www.ebay.com/itm/186836291616), [Newegg](https://www.newegg.com/p/1DJ-01D7-00005)) |

### Requirements

- Two Apple Silicon Macs on **macOS 14 (Sonoma) or later**
- Both Macs on the same **LAN** or **Tailscale** network
- [BlackHole 2ch](https://existential.audio/blackhole/) on both Macs (free; the one-line installer and Homebrew install it for you)

### Install (on both Macs)

MicHop is signed with a self-signed certificate and is **not notarized** (no paid Apple Developer account). Each method below explains how to get past Gatekeeper.

#### ① One line (recommended)

```bash
curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash
```

The script checks for Apple Silicon and macOS 14+, installs BlackHole 2ch with Homebrew if needed (or points you to the BlackHole download page), downloads the latest release, verifies its SHA-256, installs `/Applications/MicHop.app`, removes the quarantine flag and opens the app. You can run it again at any time to upgrade.

#### ② Homebrew

```bash
brew trust --cask lp250isme/tap/michop   # Homebrew asks you to trust third-party taps once
brew install --cask lp250isme/tap/michop
```

The cask installs BlackHole 2ch as a dependency and clears the quarantine flag after install.

#### ③ Manual download

1. Download `MicHop-v<version>-macos-arm64.zip` from [GitHub Releases](https://github.com/lp250isme/michop/releases/latest) and drag `MicHop.app` into `/Applications`.
2. Install BlackHole 2ch: `brew install --cask blackhole-2ch && sudo killall coreaudiod`, or use the [BlackHole download page](https://existential.audio/blackhole/).
3. Let macOS open the app. Do **one** of these:
   - **macOS 15 or later**: open MicHop once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. (On macOS 14 you can also Control-click the app and choose **Open**.)
   - Or run: `xattr -dr com.apple.quarantine /Applications/MicHop.app`

> **Tip**: Installing BlackHole can switch your system default input to `BlackHole 2ch`. Switch it back in **System Settings → Sound → Input** and only choose BlackHole 2ch inside your dictation app.

#### Upgrading from MicBridge (v0.4.x)

- The in-app updater of MicBridge cannot install MicHop. Run the one-line installer once on **both** Macs. It quits MicBridge and moves `/Applications/MicBridge.app` to the Trash, so its Launch at Login entry cannot start it again and take UDP port 48200.
- Your settings move automatically: `~/.config/mic-bridge/config.json` is copied to `~/.config/michop/config.json` (the old file stays).
- The bundle ID changed to `me.kv.michop`, so macOS asks for microphone permission again and Launch at Login must be turned on again.
- v0.5.0 encrypts audio and does not talk to v0.4.x. Until both Macs are updated, the menu bar shows "對端版本過舊，請更新至 MicHop" (the peer is out of date).

#### Let an AI coding agent do it

Paste this into Claude Code, Codex, Gemini CLI or Cursor:

````text
Please install and set up MicHop (https://github.com/lp250isme/michop) so my two Macs share one USB microphone:

1. Run: curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash
2. Find my USB microphone name (`system_profiler SPAudioDataType`) and this Mac's LAN/Tailscale IP (`tailscale ip -4` or `ipconfig getifaddr en0`).
3. Ask me for the other Mac's IP. Generate one shared secret and write `~/.config/michop/config.json` on both Macs with the peer IP, `port: 48200`, the same `sharedSecret` and my mic keyword.
4. Restart MicHop, check that UDP 48200 is listening (`lsof -nP -iUDP:48200`), and remind me to allow microphone access and pick `BlackHole 2ch` in my dictation app.
````

#### Build from source

```bash
git clone https://github.com/lp250isme/michop.git
cd michop
scripts/package_app.sh
cp -R MicHop.app /Applications/
open /Applications/MicHop.app
```

### Pair the two Macs

1. On first launch, allow **Microphone** access and choose whether to **Launch at Login**.
2. Click the MicHop icon in the menu bar and expand **連線與裝置設定** (Connection & Device Settings):
   - **Peer IP / Host**: the other Mac's LAN or Tailscale IP, for example `100.64.0.2`.
   - **Shared Secret**: copy it from one Mac and paste the same value on the other.
   - **Source Mic Keyword**: pick your USB mic from **偵測到的麥克風** (detected microphones), or type a keyword such as `BOYA`, `Shure` or `Yeti`.
   - **Virtual Device Keyword**: keep `BlackHole 2ch`.
   - Click **套用並儲存** (Save & Apply).
3. In your dictation or call app on **both** Macs, choose **BlackHole 2ch** as the microphone.

### Encryption & performance

Since v0.5.0 every packet is encrypted with **ChaCha20-Poly1305** (CryptoKit). The 32-byte key comes from your shared secret via **HKDF-SHA256** and is derived once per secret change. The plaintext header (version, type, per-launch `sessionID`, 64-bit sequence) is the AEAD associated data, the nonce is `sessionID || sequence`, and a 64-packet sliding replay window rejects duplicated, stale and retired-session packets. v0.4.x (MicBridge) peers are refused with a clear "peer too old" warning in the menu bar, so **update both Macs together**.

Measured on an Apple M1 (8 cores), macOS 27.0, release build, 480-sample (10 ms) packets, median of 7 × 20,000 runs, 3 separate runs per codec:

| Codec | Packet size | Encode µs/packet | Decode µs/packet | CPU at real-time rate (% of one core) | Benchmark RSS |
|---|---|---|---|---|---|
| v1 SHA-256 tag (before, plaintext) | 976 B | 1.12–1.20 | 1.99–2.25 | 0.031–0.034 % | 8.4 MB |
| v2 ChaCha20-Poly1305 (after) | 994 B | 3.96–4.30 | 5.59–7.30 | 0.097–0.113 % | 8.5 MB |

"CPU at real-time rate" is (encode + decode) × 100 packets/s each way. Encryption adds about 0.07 % of one core and 18 bytes per packet (still well below the 1280-byte Tailscale MTU); HKDF key derivation costs about 4 µs once.

Reproduce:

```bash
swift run -c release MicHopBench       # both codecs, latency table
.build/release/MicHopBench v1          # one codec per process for a clean RSS reading
.build/release/MicHopBench v2
```

To measure the whole running app instead (audio units, UI, network): `ps -o %cpu=,rss= -p $(pgrep -x MicHop)` once per second for a minute while streaming, on both the sender and the receiver.

### Troubleshooting

- **"Damaged" or "cannot be opened"**: see step 3 of the manual download, or run `xattr -dr com.apple.quarantine /Applications/MicHop.app`.
- **Menu bar says the peer is out of date**: the other Mac still runs MicBridge v0.4.x. Install MicHop there too.
- **Sender meter stays at `-60 dB`**: enable MicHop in **System Settings → Privacy & Security → Microphone**, then click **重新掃描** (Rescan).
- **Peer shows 等待中 (waiting)**: check that both Macs use the same shared secret and UDP port (`48200`), that `ping <peer-ip>` works, and that the macOS firewall allows incoming connections for MicHop.
- **Installed BlackHole while MicHop was running**: run `sudo killall coreaudiod`, then quit and reopen MicHop.

### Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/uninstall.sh | bash
```

The script removes `/Applications/MicHop.app` and prints the commands to remove the settings, the microphone permission record and BlackHole 2ch.

### Development & tests

```bash
swift build && swift test
swift run -c release MicHopBench
scripts/release.sh          # local release build; needs the "MicHop Self-Signed" certificate
```

Settings live in `~/.config/michop/config.json`. Packaging a Homebrew tap: [docs/homebrew-tap.md](docs/homebrew-tap.md). Can MicHop drop BlackHole? See [docs/virtual-mic-research.md](docs/virtual-mic-research.md).

---

<a id="繁體中文"></a>

## 繁體中文

**一支麥克風、兩台 Mac，插在哪台都不用管，兩台都能語音輸入。**

MicHop 是用原生 Swift 寫的 macOS 選單列小工具，透過區網或 Tailscale 讓兩台 Mac 共用一支 USB 麥克風。插著麥克風的那台把聲音送到另一台，兩台都把麥克風看成 **BlackHole 2ch**。把線換插到另一台，約 1 秒內兩台自動互換角色。

### 示範

<!-- DEMO：之後換成 assets/demo.gif（≤ 8 MB、15–25 秒、兩台螢幕並排的 2× Retina 裁切）。 -->
> **示範 GIF 準備中。** 建議分鏡：
> 1. 兩台 Mac 並排，USB 麥克風插在左邊那台；選單列圖示分別顯示「發送端」（左）與「接收端」（右）。
> 2. 對麥克風講話：**右邊** Mac 的 Typeless 打出整句話，左邊的電平條同時跳動。
> 3. 拔下麥克風改插右邊那台，約 1 秒內兩台圖示互換。
> 4. 再講一次：換成**左邊** Mac 打字，全程沒動任何設定。
> 5. 結尾卡：`curl … install.sh | bash` 與 repo 連結。

### 適合誰

- **兩台 Mac 都要語音輸入**：Typeless、Superwhisper、MacWhisper、macOS 聽寫，或任何能選麥克風的 App。
- **公司工作機＋私人電腦同一張桌**：一支好麥克風兩台共用，不用 USB 切換器，換台用也不用拔線。
- **在任一台開會**：Zoom、Meet、Teams 在哪台開都有麥克風。

### 運作方式與特色

- **自動分配角色**：監聽 CoreAudio 熱插拔事件。插著麥克風的那台是**發送端**，同時寫進本機 BlackHole 2ch 並以 UDP 送給對端；另一台是**接收端**，把收到的聲音寫進它的 BlackHole 2ch。
- **不動系統音訊設定**：AUHAL 明確綁定裝置 ID，絕不改 macOS 預設輸入／輸出。
- **輕量**：48 kHz 16-bit 單聲道、每包 10 ms（約 100 KB/s），20 ms 抖動緩衝；電平條只在點開選單時重繪。
- **加密**：ChaCha20-Poly1305，金鑰經 HKDF 推導，並防重放（細節見下方）。
- **免帳號、無遙測**：MicHop 只連線到你的另一台 Mac（UDP）與 GitHub Releases（檢查與下載更新）。
- **遠端桌面不回音**：只有其他 App 真的開著輸入時，才輸出到 BlackHole。
- **最高 +40 dB 增益**（約 100 倍），附軟限幅防破音，麥克風離座位遠也收得到。
- **省心**：首次啟動詢問是否登入時自動啟動，未設定時自動展開設定，App 內一鍵更新並驗證 SHA-256。

### 比較

查詢日期 2026-12-09。「未知」表示附上的來源沒有寫，表中沒有任何推測值。

| | 換插麥克風自動換邊 | 兩台同時可用 | 最低 macOS | 加密 | 額外 driver | 價格 |
|---|---|---|---|---|---|---|
| **MicHop** | 是（[運作方式](#運作方式與特色)） | 是 | 14 | 是，ChaCha20-Poly1305（[細節](#加密與效能)） | BlackHole 2ch（免費） | 免費，MIT |
| [Telemic](https://telemic.app/) | 未知（[官網](https://telemic.app/)） | 未知（[官網](https://telemic.app/)） | 26（[官網](https://telemic.app/)） | 是，QUIC/TLS 1.3＋憑證釘選（[GitHub](https://github.com/peakviber/telemic)） | 自帶 HAL 虛擬麥克風 driver，需管理員密碼（[GitHub](https://github.com/peakviber/telemic)） | 免費，MIT（[官網](https://telemic.app/)） |
| [AudioHub](https://github.com/Tularity/AudioHub) | 未知（[README](https://github.com/Tularity/AudioHub)） | 未知（[wiki](https://github.com/Tularity/AudioHub/wiki)） | 11.0（[wiki](https://github.com/Tularity/AudioHub/wiki)） | 未知（[wiki](https://github.com/Tularity/AudioHub/wiki)） | 「Driverless」模式不需要；「Virtual」模式要另裝 driver（[wiki](https://github.com/Tularity/AudioHub/wiki)） | 未知；授權 Apache-2.0（[README](https://github.com/Tularity/AudioHub)） |
| [VirtualHere](https://www.virtualhere.com/) | 未知（[client 頁](https://www.virtualhere.com/usb_client_software)） | 否：一個裝置同時只能給一個 client（[VirtualHere 論壇回覆](https://www.virtualhere.com/node/509)） | 12（[client 頁](https://www.virtualhere.com/usb_client_software)） | 支援 SSL（[client 頁](https://www.virtualhere.com/usb_client_software)） | 不需要，但 macOS client 頁註明麥克風與網路攝影機無法使用（[client 頁](https://www.virtualhere.com/usb_client_software)） | 每台 server 一次性 US$49，client 免費（[購買頁](https://www.virtualhere.com/purchase)） |
| USB 切換器（例：UGREEN 2 進 4 出） | 否，手動按鈕（[Amazon](https://www.amazon.com/UGREEN-Selector-Computers-Peripheral-Switcher/dp/B01N6GD9JO)） | 否，按鈕把全部裝置切給一台（推論）（[eBay](https://www.ebay.com/itm/186836291616)） | 未知 | 不適用（不走網路） | 不需要 | 第三方賣場約 US$25–30，價格會變動（[eBay](https://www.ebay.com/itm/186836291616)、[Newegg](https://www.newegg.com/p/1DJ-01D7-00005)） |

### 環境需求

- 兩台 Apple Silicon Mac，**macOS 14（Sonoma）以上**
- 兩台在同一個**區網**或 **Tailscale** 網路
- 兩台都裝 [BlackHole 2ch](https://existential.audio/blackhole/)（免費；一行指令與 Homebrew 會自動安裝）

### 安裝（兩台 Mac 都要做）

MicHop 用自簽憑證簽章、**沒有經過公證**（沒有付費的 Apple 開發者帳號）。下面每種方式都寫了怎麼通過 Gatekeeper。

#### ① 一行指令（推薦）

```bash
curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash
```

腳本會檢查 Apple Silicon 與 macOS 14 以上、需要時用 Homebrew 安裝 BlackHole 2ch（沒有 Homebrew 就提示 BlackHole 官方下載頁）、下載最新 release 並驗證 SHA-256、裝到 `/Applications/MicHop.app`、清掉隔離屬性並打開 App。可重複執行，用來升級也行。

#### ② Homebrew

```bash
brew trust --cask lp250isme/tap/michop   # Homebrew 要求先信任第三方 tap，只需一次
brew install --cask lp250isme/tap/michop
```

cask 會自動先裝 BlackHole 2ch，安裝後清掉隔離屬性。

#### ③ 手動下載 zip

1. 到 [GitHub Releases](https://github.com/lp250isme/michop/releases/latest) 下載 `MicHop-v<版本>-macos-arm64.zip`，把 `MicHop.app` 拖進 `/Applications`。
2. 安裝 BlackHole 2ch：`brew install --cask blackhole-2ch && sudo killall coreaudiod`，或到 [BlackHole 下載頁](https://existential.audio/blackhole/)。
3. 讓 macOS 允許打開，下面**擇一**：
   - **macOS 15 以後**：先打開 MicHop 一次，再到「**系統設定 → 隱私權與安全性**」按「**強制打開**」。（macOS 14 也可以按住 Control 點 App 選「打開」。）
   - 或執行：`xattr -dr com.apple.quarantine /Applications/MicHop.app`

> **提醒**：裝完 BlackHole 後，macOS 可能把系統預設麥克風切成 `BlackHole 2ch`。請到「**系統設定 → 聲音 → 輸入**」改回原本的麥克風，只在語音輸入 App 裡選 BlackHole 2ch。

#### 從 MicBridge（v0.4.x）升級

- MicBridge 的 App 內更新無法裝 MicHop，請在**兩台**各跑一次一行安裝指令。腳本會結束 MicBridge，並把 `/Applications/MicBridge.app` 移到垃圾桶，避免它的「登入時啟動」再把它叫起來搶 UDP 48200。
- 設定自動搬家：`~/.config/mic-bridge/config.json` 會複製到 `~/.config/michop/config.json`（舊檔保留）。
- Bundle ID 改成 `me.kv.michop`，macOS 會再問一次麥克風權限，「登入時啟動」也要重開一次。
- v0.5.0 起音訊加密，和 v0.4.x 不互通。兩台都更新前，選單列會顯示「對端版本過舊，請更新至 MicHop」。

#### 丟給 AI 幫你裝

把下面這段貼給 Claude Code、Codex、Gemini CLI 或 Cursor：

````text
請幫我安裝並設定 MicHop（https://github.com/lp250isme/michop），讓我的兩台 Mac 共用一支 USB 麥克風：

1. 執行：curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash
2. 查本機 USB 麥克風名稱（`system_profiler SPAudioDataType`）與這台的區網／Tailscale IP（`tailscale ip -4` 或 `ipconfig getifaddr en0`）。
3. 問我另一台 Mac 的 IP，產生一把共用金鑰，幫兩台寫好 `~/.config/michop/config.json`（對端 IP、`port: 48200`、相同 `sharedSecret`、我的麥克風關鍵字）。
4. 重開 MicHop，確認 UDP 48200 有在監聽（`lsof -nP -iUDP:48200`），最後提醒我允許麥克風權限，並在語音輸入 App 選 `BlackHole 2ch`。
````

#### 從原始碼編譯

```bash
git clone https://github.com/lp250isme/michop.git
cd michop
scripts/package_app.sh
cp -R MicHop.app /Applications/
open /Applications/MicHop.app
```

### 兩台配對

1. 首次打開時允許**麥克風**權限，並選擇要不要「**登入時自動啟動**」。
2. 點選單列的 MicHop 圖示 → 展開「**連線與裝置設定**」：
   - **對端 IP / Host**：另一台的區網或 Tailscale IP，例如 `100.64.0.2`。
   - **共用金鑰**：從其中一台複製，貼到另一台（兩台要完全一樣）。
   - **來源麥克風關鍵字**：從「**偵測到的麥克風**」選你的 USB 麥克風，或輸入 `BOYA`、`Shure`、`Yeti` 之類的關鍵字。
   - **虛擬通道關鍵字**：維持 `BlackHole 2ch`。
   - 按「**套用並儲存**」。
3. **兩台**的語音輸入或會議 App 都把麥克風選成 **BlackHole 2ch**。

### 加密與效能

v0.5.0 起每個封包都用 **ChaCha20-Poly1305**（CryptoKit）加密。32 bytes 金鑰由共用金鑰經 **HKDF-SHA256** 推導，只在金鑰變更時算一次。明文標頭（版本、類型、每次啟動隨機的 `sessionID`、64-bit 序號）作為 AEAD 的 AAD，nonce 為 `sessionID || sequence`；64 包滑動視窗拒收重複、過舊與已退役 session 的封包。v0.4.x（MicBridge）的對端會被拒收，選單列顯示「對端版本過舊」，所以**兩台要一起更新**。

實測環境：Apple M1（8 核）、macOS 27.0、release build，每包 480 樣本（10 ms），7 輪 × 20,000 次取中位數，每種編解碼分別跑 3 次：

| 編解碼 | 封包大小 | 編碼 µs/包 | 解碼 µs/包 | 即時串流 CPU（單核 %） | 量測程式 RSS |
|---|---|---|---|---|---|
| v1 SHA-256 驗證碼（加密前，明文） | 976 B | 1.12–1.20 | 1.99–2.25 | 0.031–0.034 % | 8.4 MB |
| v2 ChaCha20-Poly1305（加密後） | 994 B | 3.96–4.30 | 5.59–7.30 | 0.097–0.113 % | 8.5 MB |

「即時串流 CPU」＝（編碼＋解碼）× 每秒雙向各 100 包。加密約多用單核 0.07 %，每包多 18 bytes（仍遠低於 Tailscale MTU 1280）；HKDF 推導金鑰只跑一次，約 4 µs。

重現方式：

```bash
swift run -c release MicHopBench       # 兩種編解碼一起量，輸出延遲表
.build/release/MicHopBench v1          # 一個行程只量一種，RSS 才乾淨
.build/release/MicHopBench v2
```

要量整個 App（含音訊、UI、網路）：串流時在發送端與接收端各跑 `ps -o %cpu=,rss= -p $(pgrep -x MicHop)`，每秒一次、量一分鐘。

### 常見問題排查

- **顯示「已損毀」或「無法打開」**：照手動下載第 3 步，或執行 `xattr -dr com.apple.quarantine /Applications/MicHop.app`。
- **選單列顯示對端版本過舊**：另一台還在跑 MicBridge v0.4.x，那台也裝 MicHop。
- **發送端電平條一直停在 `-60 dB`**：到「系統設定 → 隱私權與安全性 → 麥克風」勾選 MicHop，再按「重新掃描」。
- **對端一直顯示「等待中」**：確認兩台的共用金鑰與 UDP Port（`48200`）一致、`ping <對端 IP>` 通，且 macOS 防火牆允許 MicHop 的傳入連線。
- **先開 MicHop 才裝 BlackHole**：執行 `sudo killall coreaudiod`，再把 MicHop 結束重開。

### 移除

```bash
curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/uninstall.sh | bash
```

腳本會移除 `/Applications/MicHop.app`，並列出刪除設定檔、麥克風權限紀錄與 BlackHole 2ch 的指令。

### 開發與測試

```bash
swift build && swift test
swift run -c release MicHopBench
scripts/release.sh          # 本機發版產物，需要鑰匙圈裡有「MicHop Self-Signed」憑證
```

設定檔位於 `~/.config/michop/config.json`。Homebrew tap 做法見 [docs/homebrew-tap.md](docs/homebrew-tap.md)；能不能不裝 BlackHole，見 [docs/virtual-mic-research.md](docs/virtual-mic-research.md)。

---

## License

[MIT](LICENSE) · Third-party notices: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
