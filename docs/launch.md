# MicHop 發文草稿

> 只是草稿，**還沒發佈**。連結一律用 `https://go.kvcc.me/michop`（佔位：短址還沒建，發文前要在 go.kvcc.me Console 建好並 `curl -sI` 確認 302 指向 GitHub repo）。
> 發文前確認：v0.5.0 release 已上傳、示範 GIF 已錄好放進 README、`install.sh` 用真 release 跑過一次。

共同重點（各平台挑著用）：

- 一支麥克風、兩台 Mac，插在哪台都不用管，兩台都能語音輸入。
- 插拔約 1 秒內自動換邊；不改系統預設輸入／輸出。
- 區網或 Tailscale UDP，ChaCha20-Poly1305 加密＋防重放；編解碼約占單核 0.1 %。
- 原生 Swift 選單列 App，macOS 14+、Apple Silicon，MIT 開源、免費。
- 需要免費的 BlackHole 2ch；沒有付費 Developer 帳號，用自簽憑證，沒有公證（首次打開要清 quarantine，一行安裝指令會自動處理）。

---

## X（Twitter）中文

```text
公司工作機＋自己的 Mac 共用一支 USB 麥克風，以前要拔來拔去。

做了 MicHop：一支麥克風、兩台 Mac，插在哪台都不用管，兩台都能語音輸入（Typeless、Superwhisper 都行）。

· 插拔 1 秒自動換邊
· 區網 / Tailscale，ChaCha20-Poly1305 加密
· 原生 Swift 選單列 App，MIT 免費

https://go.kvcc.me/michop
```

## X（Twitter）English

```text
I use one USB mic with two Macs (work + personal) and got tired of re-plugging it.

So I built MicHop: one mic, two Macs. Plug it into either one and both can dictate (Typeless, Superwhisper, anything that picks a mic).

· swaps sides ~1s after you move the cable
· LAN or Tailscale, ChaCha20-Poly1305 encrypted
· native Swift menu bar app, MIT, free

https://go.kvcc.me/michop
```

---

## Show HN

**標題**（≤ 80 字元）：

```text
Show HN: MicHop – one USB mic, two Macs, plug it into either and both can use it
```

**URL 欄**：`https://go.kvcc.me/michop`

**內文**：

```text
I work on two Macs side by side (a company laptop and my own machine) and do most of my writing by voice. I have one good USB mic. Moving the cable meant the other Mac lost its microphone, and a USB switch only gives the mic to one machine at a time.

MicHop is a small native Swift menu bar app. Whichever Mac has the mic plugged in becomes the sender: it captures the mic with an AUHAL unit bound to that device ID (it never touches your system default input/output), feeds its own BlackHole 2ch, and streams 48 kHz 16-bit mono over UDP to the other Mac, which plays it into its BlackHole 2ch. Your dictation app on both Macs just picks "BlackHole 2ch". Move the cable and the roles swap in about a second.

Some details that might interest HN:

- Packets are 10 ms frames, encrypted with ChaCha20-Poly1305 (CryptoKit). The key comes from a shared secret via HKDF-SHA256; the nonce is a random per-launch session ID plus a 64-bit sequence, so it never repeats under one key. A 64-packet sliding window rejects replays while tolerating UDP reordering.
- Codec cost on an M1: about 10 µs per packet encode + decode, around 0.1 % of one core at the real stream rate. Benchmark is in the repo (swift run -c release MicHopBench).
- BlackHole output is gated: it only plays while some app actually has an input stream open, so remote-desktop tools that keep the device open don't echo it.
- I don't have a paid Apple Developer account, so it is signed with a fixed self-signed certificate and not notarized. The install script verifies the release SHA-256 and clears the quarantine flag; you can of course build it from source.

Limitations: Apple Silicon and macOS 14+ only, exactly two Macs, and it still needs BlackHole 2ch for the virtual input device. I looked into shipping my own driver; without notarization it is not worth it yet (notes in docs/virtual-mic-research.md).

MIT licensed. Feedback welcome, especially on the protocol.
```

---

## Reddit r/macapps

**標題**：

```text
[Free/Open Source] MicHop – share one USB microphone between two Macs, plug it into either and both can dictate
```

**內文**：

```text
Disclosure: I'm the developer. It's free and MIT licensed, no account, no telemetry.

**The problem:** I have a work Mac and a personal Mac on the same desk and one good USB mic. I dictate a lot (Typeless / Superwhisper). Whichever Mac didn't have the mic plugged in had no mic.

**What MicHop does:**

- Plug the mic into either Mac. That Mac becomes the sender, the other the receiver, automatically (about 1 second after you move the cable).
- Both Macs can use the mic at the same time: in your dictation or call app, pick "BlackHole 2ch" on both.
- Works over your LAN or Tailscale. Audio is encrypted (ChaCha20-Poly1305).
- Never changes your system default input/output.
- Native Swift menu bar app: live level meter, gain boost up to +40 dB with a soft limiter, launch at login, one-click updates.

**Requirements:** two Apple Silicon Macs on macOS 14+, free BlackHole 2ch on both.

**Install:** one line (`curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash`), Homebrew tap, or download the zip.

Heads-up: I don't have a paid developer account, so the app is self-signed and not notarized. The installer verifies the SHA-256 and removes the quarantine flag for you; if you download the zip by hand, macOS 15+ will ask you to approve it in Privacy & Security.

Link: https://go.kvcc.me/michop

Happy to answer questions or take feature requests.
```

---

## PTT Mac 板

**標題**：

```text
[分享] MicHop：一支 USB 麥克風兩台 Mac 共用（免費開源）
```

**內文**：

```text
自己做的小工具，免費、MIT 開源，分享給同樣兩台 Mac 的人。

【痛點】
桌上一台公司工作機、一台自己的 Mac，只有一支好的 USB 麥克風。
平常大量用 Typeless／Superwhisper 語音輸入，
麥克風插在 A 台，B 台就沒麥克風；USB 切換器也只能一次給一台。

【MicHop 做什麼】
一支麥克風、兩台 Mac，插在哪台都不用管，兩台都能語音輸入。

  ‧ 麥克風插哪台，那台自動當發送端，另一台當接收端（換插約 1 秒切好）
  ‧ 兩台的語音輸入 App 都選「BlackHole 2ch」即可同時使用
  ‧ 區網或 Tailscale 都行，音訊 ChaCha20-Poly1305 加密
  ‧ 不會改系統預設的輸入／輸出裝置
  ‧ 原生 Swift 選單列 App：電平條、+40 dB 增益（附軟限幅）、登入自動啟動、App 內一鍵更新

【需求】
  ‧ 兩台 Apple Silicon Mac、macOS 14 以上
  ‧ 兩台都裝免費的 BlackHole 2ch（安裝指令會用 Homebrew 自動裝）

【安裝】
終端機貼一行：
curl -fsSL https://raw.githubusercontent.com/lp250isme/michop/main/install.sh | bash

【先說明】
沒有付費的 Apple 開發者帳號，App 是自簽、沒有公證。
一行指令會驗 SHA-256 並自動清掉隔離屬性；
手動下載 zip 的話，macOS 15 以後要到「系統設定 → 隱私權與安全性」按「強制打開」。

GitHub：https://go.kvcc.me/michop

有問題或想要的功能歡迎推文或站內信。
```
