# 能不能不裝 BlackHole？自有虛擬麥克風調查

> 調查日期：2026-12-09。只調查，沒有實作。
> 前提：MicHop 是 MIT 授權；作者沒有付費 Apple Developer 帳號（沒有 Developer ID、不能公證、拿不到 DriverKit entitlement）。
> 「未查到」表示找不到可信來源；標「未逐字驗證」的內容只來自搜尋摘要，不能當定論。

## 結論

**現在不值得直接做。先花 1 天在 macOS 26 實機上試做（spike），通過了才投入。**

- 唯一技術上可行的路是**自寫 CoreAudio AudioServerPlugIn（HAL plug-in）**，可用 MIT 授權的 libASPL。
- AudioDriverKit 走不通：虛擬音訊驅動拿不到 entitlement。
- macOS 內建功能（AVB、Aggregate Device、Process Tap）都不能憑空產生一支可被其他 App 選的輸入裝置。
- 關鍵未知：**沒有 Developer ID、沒有公證的 `.driver`，在 macOS 15／26（SIP 開啟）會不會被 AMFI 拒絕載入**。找到的證據互相矛盾，而且沒有一則是 Apple 的一手來源。
- 就算做成，安裝仍要管理者密碼。和現在「brew 裝 BlackHole」相比，使用者省掉的只是多裝一個套件。

## 方案比較

| 方案 | 需要 sudo | 未公證會被擋嗎 | 使用者授權步驟 | 開發／維護工作量 |
|---|---|---|---|---|
| 1. 自寫 AudioServerPlugIn（libASPL） | 要 | 未確定，來源矛盾 | 輸入一次管理者密碼；coreaudiod 重啟 | 約 6–10 人日（估計）；每年大版本中度風險 |
| 2. AudioDriverKit `.dext` | 不用 | 會擋：拿不到 entitlement，ad-hoc 只能在關閉 SIP 時跑 | 系統設定核准系統延伸（但做不出來） | 高，實質不可行 |
| 3a. AVB（網路音訊） | 不用 | 不適用 | — | 不可行：只能連外部 AVB 硬體 |
| 3b. Aggregate Device | 不用 | 不適用 | — | 不可行：子裝置必須已存在 |
| 3c. Core Audio Process Tap（14.2+） | 不用 | 不適用 | — | 不可行：只能擷取別的 App 的輸出，方向相反 |
| 4. 維持 BlackHole 2ch（現況） | 要（brew 安裝時） | 不會：BlackHole 由作者簽章公證 | 輸入一次管理者密碼 | 零 |

## 方案 1：自寫 AudioServerPlugIn（HAL plug-in）

`.driver` bundle 放在 `/Library/Audio/Plug-Ins/HAL/`，由 coreaudiod 載入。MicHop 再透過 Mach service 或共享記憶體把 PCM 送進去，裝置就以「MicHop Microphone」出現在每個 App 的麥克風清單。

1. **sudo**：要。寫入 `/Library/Audio/Plug-Ins/HAL/` 與重啟 coreaudiod 都需要管理者權限。
   - 安裝步驟範例（`sudo cp -R`、`chown root:wheel`、重啟 coreaudiod）：[Orra PR #67](https://github.com/db-ol/Orra/pull/67)。
   - SIP 開啟時 `launchctl kickstart` 會回 `Operation not permitted`，要改用 `sudo killall coreaudiod`：[eqMac #1051](https://github.com/bitgapp/eqMac/issues/1051)。
   - BlackHole 的移除文件也用同一套：[BlackHole wiki](https://github.com/ExistentialAudio/BlackHole/wiki/Uninstallation)。
2. **未公證會不會被擋**：**未確定**。
   - 說會擋：[OpenConnct README](https://github.com/trsdn/OpenConnct) 稱 ad-hoc 簽章會被 HAL 拒絕。[cm108-macos README](https://github.com/alkaid-ops/cm108-macos) 稱 ad-hoc 會被 AMFI 拒，但免費 Apple ID 的 Apple Development 憑證可以；不過它的[實測文件](https://github.com/alkaid-ops/cm108-macos/blob/main/docs/RH899X_HAL_LOAD_TEST.md)是在 SIP 關閉的機器上做的。[Halfbakedlab issue #5](https://github.com/Halfbakedlab/halfbakedlab-mic/issues/5) 稱 macOS 15 起拒絕 ad-hoc（未逐字驗證）。
   - 說可以：[Orra PR #67](https://github.com/db-ol/Orra/pull/67) 稱 ad-hoc 版本在 2026-10 手動安裝後可用，但沒寫 macOS 版本與 SIP 狀態。
   - Apple 一手來源：未查到明文規定。Apple DTS 在[論壇](https://developer.apple.com/forums/thread/676781)只建議簽成 Developer ID 並公證後再測（未逐字驗證）。
   - 兩派都只有 README 斷言、沒附 log。MicHop 現在用的固定自簽憑證，在這個場景下是否等同 ad-hoc，也未查到。
   - 已知會出問題的情況：直接覆蓋舊 bundle 會讓 plug-in host 因簽章失效被殺掉，要先刪除再複製（[eqMac #1051](https://github.com/bitgapp/eqMac/issues/1051)）。bundle 帶額外 xattr 時，macOS 26 會靜默不載入，安裝時要 `xattr -cr`（[BlackHole #908](https://github.com/ExistentialAudio/BlackHole/issues/908)）。
3. **使用者授權步驟**：輸入一次管理者密碼；coreaudiod 重啟時所有 App 的音訊中斷 1–2 秒。不需要「系統延伸」核准頁（那是 DriverKit 才有）。語音輸入 App 讀虛擬裝置時，需要麥克風權限的是那個 App（它們本來就有）。
4. **工作量**：約 6–10 人日（調查者估計，非來源數字）。
   - libASPL 做出單一輸入裝置＋環形緩衝＋IPC：約 3–5 人日。
   - 安裝／移除／重啟 coreaudiod／簽章腳本、時脈漂移、測試：約 3–5 人日。
   - 維護風險中等：HAL plug-in API 從 OS X 10.9 起穩定，風險在簽章／AMFI 政策與 coreaudiod 沙箱每年可能改變。Mach service 要列在 `Info.plist` 的 `AudioServerPlugIn_MachServices`（[Apple Forums 22659](https://developer.apple.com/forums/thread/22659)）。plug-in 當掉會連帶讓 coreaudiod 當掉，所有 App 都會沒聲音。

## 方案 2：Apple AudioDriverKit（`.dext`）

1. **sudo**：不用。App 放在 `/Applications`，以 `OSSystemExtensionRequest` 啟用。
2. **未公證會不會被擋**：**會**。需要 `com.apple.developer.driverkit.family.audio` 等受限 entitlement，要向 Apple 申請，還要 Developer ID 與公證。WWDC21 講者表示沒有硬體的虛擬音訊驅動不會獲得 entitlement，應繼續用 audio server plug-in（[論壇轉述](https://developer.apple.com/forums/thread/682035)）。ad-hoc 的 dext 只能在關閉 SIP 並開啟 `systemextensionsctl developer` 時執行（[Apple 範例](https://developer.apple.com/documentation/coreaudio/building-an-audio-server-plug-in-and-driver-extension)，未逐字驗證）。要使用者關閉 SIP 不可接受。
3. **使用者授權步驟**：到「系統設定 → 隱私權與安全性」核准系統延伸。
4. **工作量**：高，而且拿不到 entitlement，等於做不出來。

## 方案 3：macOS 內建功能

- **AVB**：「音訊 MIDI 設定」的網路裝置瀏覽器只能連接外部 AVB 硬體（[Apple 支援](https://support.apple.com/guide/audio-midi-setup/set-up-audio-devices-ams59f301fda/mac)）。未查到 macOS 能自己宣告虛擬 AVB 輸入端點，判定不可行（推論）。
- **Aggregate Device**：只能把現有裝置組合起來（`AudioHardwareCreateAggregateDevice` 可建立其他 App 看得到的聚合裝置）。子裝置必須已經存在，沒有可以讓 App 灌入 PCM 的子裝置，所以還是得先有 BlackHole 這類 loopback（[VirtualMic](https://github.com/wupeng1640/VirtualMic) 也是這個做法）。
- **Core Audio Process Tap**（macOS 14.2+）：用途是擷取其他 App 的輸出，不能反過來產生輸入裝置（[Apple 文件](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)，未逐字驗證）。
- 三者都不需要 sudo，也沒有簽章問題，但都做不到 MicHop 要的事。

## 方案 4：其他

- **維持 BlackHole 2ch 當外部相依（現況）**：MicHop 不打包、不複製它的程式碼，只把它當使用者自己安裝的音訊裝置。`brew install --cask blackhole-2ch` 已經整合進 `install.sh` 與 Homebrew cask。
- **Soundflower**：MIT，但它是 kext，README 表示不支援 Apple Silicon（[repo](https://github.com/mattingalls/Soundflower)）。不可行。
- **roc-vad**：HAL plug-in，MPL-2.0（[repo](https://github.com/roc-streaming/roc-vad)），只能參考做法。
- **付費 Loopback 等商用軟體**：違反「免費」目標，不列入。

## 授權紅線

- BlackHole 是 **GPL-3.0**，MicHop 是 **MIT**：**絕不複製 BlackHole 的任何程式碼**，連改寫片段都不行，只能參考公開文件描述的做法。
- 可以參考或使用的只有 Apple 範例程式碼授權與 MIT／BSD／Apache 授權的程式碼，用到時要在 [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) 註明出處與授權全文。

| 名稱 | 授權 | 能怎麼用 |
|---|---|---|
| [Apple「Creating an Audio Server Driver Plug-in」範例](https://developer.apple.com/documentation/coreaudio/creating-an-audio-server-driver-plug-in) | Apple 範例程式碼授權 | 可參考、可改寫，保留授權聲明 |
| [libASPL](https://github.com/gavv/libASPL) | MIT（內含 Apple 範例片段） | 可當相依，要附 MIT 與 Apple 範例授權全文 |
| [VirtualMic](https://github.com/wupeng1640/VirtualMic) | MIT | 寫入現有 loopback 的做法，不是 driver |
| [Soundflower](https://github.com/mattingalls/Soundflower) | MIT | 過時的 kext，不適用 |
| [BlackHole](https://github.com/ExistentialAudio/BlackHole) | GPL-3.0 | 只能參考做法 |
| [roc-vad](https://github.com/roc-streaming/roc-vad) | MPL-2.0 | 只能參考做法 |
| [eqMac](https://github.com/bitgapp/eqMac) | 未驗證 | 視為只能參考做法 |
| Orra、OpenConnct、cm108-macos 等 | 未查 | 只當簽章行為的證據，不參考程式碼 |

## 下一步：1 天 spike 的驗收方式

1. 用 libASPL 範例做一支最小的輸入裝置，分別用 ad-hoc、「MicHop Self-Signed」自簽憑證、免費 Apple Development 憑證簽章。
2. 在 macOS 26 實機（**SIP 開啟**、非 MDM 管理）安裝到 `/Library/Audio/Plug-Ins/HAL/`，`xattr -cr` 後重啟 coreaudiod。
3. 用 `log show --last 5m --predicate 'process == "coreaudiod" OR process == "amfid"'` 看有沒有被拒。
4. 通過條件：「音訊 MIDI 設定」看得到裝置，Typeless 選它之後能收到 MicHop 送進去的聲音。
5. 三種簽章都失敗：結束這條路，維持 BlackHole。任一種成功：再評估 6–10 人日的正式開發。
