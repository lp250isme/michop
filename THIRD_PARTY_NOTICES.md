# Third-Party Notices

[English](#english) | [繁體中文](#繁體中文)

<a id="english"></a>

## English

MicHop is released under the [MIT License](LICENSE).

### Code included in MicHop

**None.** MicHop contains no third-party source code and has no Swift package dependencies. It uses only Apple system frameworks that ship with macOS (CoreAudio, AVFoundation, CryptoKit, Network, SwiftUI, AppKit, ServiceManagement), under Apple's macOS license.

### Runtime dependency installed separately: BlackHole 2ch

| | |
|---|---|
| Project | [BlackHole](https://github.com/ExistentialAudio/BlackHole) by Existential Audio Inc. |
| License | GPL-3.0 |
| Relation to MicHop | MicHop uses the "BlackHole 2ch" audio device that the user installs on their own (Homebrew `blackhole-2ch` or the official installer). MicHop does not bundle, link to, modify or copy any BlackHole code. It only opens the installed device through the public CoreAudio API, like any other audio app. |

### Projects consulted for research only (no code copied)

[docs/virtual-mic-research.md](docs/virtual-mic-research.md) studied these projects to decide whether MicHop could ship its own virtual microphone. None of their code is in MicHop.

| Project | License | How it was used |
|---|---|---|
| [Apple "Creating an Audio Server Driver Plug-in" sample](https://developer.apple.com/documentation/coreaudio/creating-an-audio-server-driver-plug-in) | Apple Sample Code License | Read the documentation |
| [libASPL](https://github.com/gavv/libASPL) | MIT | Read the README and license |
| [BlackHole](https://github.com/ExistentialAudio/BlackHole) | GPL-3.0 | Read public docs and issues only; GPL code must not be copied into this MIT project |
| [roc-vad](https://github.com/roc-streaming/roc-vad) | MPL-2.0 | Read the README only |

If future MicHop code includes or adapts third-party code, it may only come from Apple sample code or MIT, BSD or Apache-2.0 projects, and this file must list the project, the source URL and the full license text.

---

<a id="繁體中文"></a>

## 繁體中文

MicHop 採用 [MIT 授權](LICENSE)。

### MicHop 內含的第三方程式碼

**無。** MicHop 不含任何第三方原始碼，也沒有 Swift 套件相依；只使用 macOS 內建的 Apple 系統框架（CoreAudio、AVFoundation、CryptoKit、Network、SwiftUI、AppKit、ServiceManagement），依 Apple 的 macOS 授權使用。

### 另行安裝的執行期相依：BlackHole 2ch

| | |
|---|---|
| 專案 | [BlackHole](https://github.com/ExistentialAudio/BlackHole)，Existential Audio Inc. |
| 授權 | GPL-3.0 |
| 與 MicHop 的關係 | MicHop 使用使用者自行安裝（Homebrew `blackhole-2ch` 或官方安裝程式）的「BlackHole 2ch」音訊裝置。MicHop 不打包、不連結、不修改也不複製任何 BlackHole 程式碼，只像一般音訊 App 一樣，透過公開的 CoreAudio API 開啟已安裝的裝置。 |

### 僅供調查參考的專案（未複製程式碼）

[docs/virtual-mic-research.md](docs/virtual-mic-research.md) 為了評估 MicHop 能否自帶虛擬麥克風而參考了下列專案，MicHop 內沒有它們的任何程式碼。

| 專案 | 授權 | 參考方式 |
|---|---|---|
| [Apple「Creating an Audio Server Driver Plug-in」範例](https://developer.apple.com/documentation/coreaudio/creating-an-audio-server-driver-plug-in) | Apple 範例程式碼授權 | 閱讀文件 |
| [libASPL](https://github.com/gavv/libASPL) | MIT | 閱讀 README 與授權 |
| [BlackHole](https://github.com/ExistentialAudio/BlackHole) | GPL-3.0 | 只讀公開文件與 issue；GPL 程式碼不得複製進本 MIT 專案 |
| [roc-vad](https://github.com/roc-streaming/roc-vad) | MPL-2.0 | 只讀 README |

日後 MicHop 若納入或改寫第三方程式碼，來源只能是 Apple 範例程式碼或 MIT、BSD、Apache-2.0 授權的專案，並須在本檔列出專案名稱、來源網址與授權全文。
