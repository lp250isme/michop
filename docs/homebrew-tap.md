# Homebrew tap：lp250isme/homebrew-tap

MicHop 沒有 Developer ID 與公證，進不了官方 `homebrew/cask`（要求公證）。改用自己的 tap，使用者就能：

```bash
brew trust --cask lp250isme/tap/michop   # 新版 Homebrew 載入第三方 tap 前要先信任一次
brew install --cask lp250isme/tap/michop
```

`Casks/michop.rb` 已放在本 repo，`scripts/release.sh` 每次發版會自動改好 `version` 與 `sha256`。tap repo 本身要你手動建一次。

## 一、建立 tap repo（只做一次）

Homebrew 規定 tap repo 名稱必須以 `homebrew-` 開頭；`lp250isme/homebrew-tap` 對應指令裡的 `lp250isme/tap`。

```bash
gh repo create lp250isme/homebrew-tap --public --description "Homebrew casks for MicHop"
git clone https://github.com/lp250isme/homebrew-tap.git ~/workspace/homebrew-tap
mkdir -p ~/workspace/homebrew-tap/Casks
```

## 二、每次發版

1. 在 michop repo 跑 `scripts/release.sh`（產生 zip、`.sha256`，並更新 `Casks/michop.rb`）。
2. 上傳 release（腳本最後會印出完整指令）：
   ```bash
   gh release create v0.5.0 build/MicHop-v0.5.0-macos-arm64.zip build/MicHop-v0.5.0-macos-arm64.zip.sha256 --title v0.5.0 --notes-file notes.md
   ```
3. 把 cask 同步到 tap 並推上去：
   ```bash
   cp Casks/michop.rb ~/workspace/homebrew-tap/Casks/michop.rb
   cd ~/workspace/homebrew-tap
   git add Casks/michop.rb && git commit -m "michop 0.5.0" && git push
   ```

順序很重要：先上傳 release，再推 cask；反過來會讓使用者在中間這段時間下載到 404。

## 三、驗證

```bash
brew update
brew trust --cask lp250isme/tap/michop
brew audit --cask --strict lp250isme/tap/michop   # 自有 tap 會對 homepage、未公證等給警告，可忽略
brew install --cask lp250isme/tap/michop
ls /Applications/MicHop.app && xattr -l /Applications/MicHop.app   # 不應出現 com.apple.quarantine
brew uninstall --cask michop
```

## cask 的設計重點

| 項目 | 寫法 | 原因 |
|---|---|---|
| 依賴 | `depends_on cask: "blackhole-2ch"` | 沒裝 BlackHole 時自動先裝 |
| 平台 | `depends_on arch: :arm64`、`macos: ">= :sonoma"` | 與 App 的最低需求一致 |
| 隔離屬性 | `postflight_steps` 的 `run` 執行 `xattr -dr com.apple.quarantine`（`writable_paths` 限定 App 本身） | 自簽、未公證，否則 macOS 15 以後首次打開會被擋 |
| 移除 | `uninstall quit: "me.kv.michop"`、`zap trash:` | `brew uninstall --zap` 會一併清掉設定檔 |
| 雜湊 | 初始為 64 個 0 | 第一次發版前用 tap 安裝會因雜湊不符直接失敗，不會裝到未驗證的檔案 |

新版 Homebrew 已棄用 `postflight` 區塊與字串版 `depends_on macos:`，本 cask 用 `postflight_steps`（在沙箱裡執行，只能寫 `writable_paths` 列出的路徑）與 `macos: :sonoma`。
