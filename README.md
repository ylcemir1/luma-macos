<p align="center">
  <img src="docs/images/hero-banner.png" alt="Luma — Native macOS Selection Translator" width="100%" />
</p>

<h1 align="center">Luma</h1>

<p align="center">
  <strong>Instant, low-power native macOS selection translator built with SwiftUI, AppKit, and Apple Translation.</strong><br/>
  Select text in Safari, PDFs, or native macOS apps — read the full translation in an auto-sized floating card with zero background clutter.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15.0%2B-0F172A?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-14B8A6?style=flat-square" alt="SwiftUI and AppKit" />
  <img src="https://img.shields.io/badge/Dependencies-Zero-22C55E?style=flat-square" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/License-MIT-3B82F6?style=flat-square" alt="MIT License" />
</p>

<p align="center">
  <a href="#visual-showcase">Showcase</a> ·
  <a href="#key-features">Features</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#privacy--low-power-design">Privacy & Battery</a> ·
  <a href="#build-test--install">Build & Install</a> ·
  <a href="KULLANIM.md">Türkçe Kılavuz</a>
</p>

---

## Why Luma?

Most macOS translators either force you into heavy Electron wrappers, inject noisy browser extensions, poll the clipboard in the background, or fail silently on Safari web content and PDF viewers.

**Luma** is a lightweight menu bar utility (`LSUIElement`) written purely with native macOS frameworks. It detects intentional text-selection gestures across apps, reads selections off the main thread via Accessibility + WebKit marker APIs, cleans broken PDF line wraps, auto-detects the language across 16 languages, and displays the entire translation cleanly right where you are reading.

---

## Visual Showcase

### 1. Selection Pill & Auto-Sized Reading Card
When you select text in Safari, a PDF, or an editor, a single minimalist **Çevir** pill appears. Clicking it opens an auto-sizing reading card that displays the **full translation**, optional macOS dictionary definition, one-click speech, copy, language swap, and expand controls — without interrupting your workflow.

<p align="center">
  <img src="docs/images/compact-card.png" alt="Luma Quick Action Pill and Compact Auto-Sized Translation Card" width="760" />
</p>

### 2. Full Translation Panel & RAM-Only Session History
Need to edit text, paste from the clipboard, capture a screen region via OCR, or revisit a recent lookup? Expand into the full floating panel or open the **RAM-only session history** (never persisted to disk).

<p align="center">
  <img src="docs/images/main-panel.png" alt="Luma Full Panel and RAM-Only Session History" width="880" />
</p>

### 3. Multi-Engine Routing, App Exclusions & Smart Preferences
Use offline **Apple Translation** by default, or switch per need to **DeepL**, **OpenAI**, **Google Gemini** (API keys stored securely in macOS Keychain), or a local **Ollama** model — alongside customizable global hotkeys and per-app auto-popup exclusions.

<p align="center">
  <img src="docs/images/settings-engines.png" alt="Luma Multi-Engine Settings and Privacy Controls" width="880" />
</p>

---

## Key Features

- **2-Tier Selection Detection (Safari, WebKit, PDFs, Native Apps)**
  - **Tier 1 (Accessibility IPC off `@MainActor`)**: Dedicated `BackgroundAXWorker` serial queue reads `AXWebArea` `AXSelectedTextMarkerRange` / `AXAttributedStringForTextMarkerRange` (multi-node Safari selections), `AXSelectedText`, `AXSelectedTextRange`, and `AXSelectedTextRanges` (PDFKit / `NSTextView`), with UI chrome filtering (`AXScrollBar`, `AXTitleBar`, etc.) and `kAXSecureTextFieldSubrole` protection.
  - **Tier 2 (On-Demand PDF Compatibility)**: For custom/PDF canvases that do not expose AX text, Luma checks `Edit → Copy` (`Cmd+C`) availability via `AXMenuBar` without touching the clipboard. Only when you explicitly trigger translation does it temporarily copy and immediately restore your previous pasteboard contents (`changeCount`-guarded).
- **Auto Language Detection & Bidirectional Auto-Swap (`NaturalLanguage`)**
  - Detects source language across **16 languages** (`TR`, `EN`, `DE`, `FR`, `ES`, `IT`, `JA`, `KO`, `ZH`, `RU`, `AR`, `PT`, `NL`, `PL`, `UK`, `SV`) using `NLLanguageRecognizer`.
  - Automatically flips to your secondary target (e.g. `TR → EN`) whenever the selected text is already in your primary target language (`TR`).
- **Auto-Sized Compact Reading Card**
  - Dynamically resizes to show the entire translation (up to 420 pt before scrolling) and repositions cleanly above or below your selection.
- **Smart PDF Line-Break & Hyphenation Cleaner**
  - Joins hyphenated line breaks (`aca-\ndemic` → `academic`) and hard-wrapped lines before translating, while preserving paragraphs and bullet/numbered lists.
- **Per-App Auto-Popup Exclusion List**
  - Suppresses the automatic selection pill in terminals and IDEs (`Terminal`, `iTerm2`, `Warp`, `Ghostty`, `VS Code`, `Cursor`, `Xcode`, `JetBrains`, `Sublime Text`, `Zed`, `Finder`) while keeping your global shortcut functional everywhere.
- **On-Device Speech & Dictionary Lookup**
  - Lazy `AVSpeechSynthesizer` pronunciation in the target language and instant `DCSCopyTextDefinition` lookup for single/two-word selections.
- **Multi-Engine Support (Offline + BYOK + Local LLM)**
  - **Apple Translation** (free, offline on-device)
  - **DeepL API** (Free & Pro endpoints)
  - **OpenAI** (configurable model & OpenAI-compatible base URL)
  - **Google Gemini** (`x-goog-api-key` header auth)
  - **Ollama** (local private LLM endpoint)
- **Screen Region OCR (`Vision`)**
  - Capture any non-selectable text inside images or scanned PDFs using `screencapture` + `VNRecognizeTextRequest`.
- **Customizable Global Hotkey & Single-Instance Guard**
  - Carbon `RegisterEventHotKey` + isolated `ShortcutRecorder` + automatic termination of duplicate Luma processes.

---

## Architecture

```mermaid
flowchart LR
    U["Mouse Drag / Multi-Click / Hotkey"] --> G["SelectionGestureTracker\n(Filters single clicks, window moves, excluded apps)"]
    G --> AX["BackgroundAXWorker\n(Serial DispatchQueue, off-MainActor)"]
    AX -->|"AX / WebKit Marker / PDFKit"| T["TextCleaner + LanguageDetector\n(PDF line-join + NLLanguageRecognizer)"]
    AX -->|"No AX text & Copy enabled"| FB["On-Demand CopySelection\n(Only on user click, restores pasteboard)"]
    FB --> T
    T --> R{"Provider Router"}
    R -->|"Default"| AP["Apple Translation\n(On-device)"]
    R -->|"BYOK (Keychain)"| EX["DeepL / OpenAI / Gemini"]
    R -->|"Local HTTP"| OL["Ollama"]
    AP --> UI["CompactResultView / PanelView\n+ SpeechPlayer + Dictionary + RAM History"]
    EX --> UI
    OL --> UI
```

---

## Privacy & Low-Power Design

- **Zero background clipboard monitoring** — `NSPasteboard.general` is never polled in the background.
- **Zero idle timers or continuous screen capture** — mouse monitoring subscribes dynamically only to required events; OCR runs solely on explicit user action.
- **Off-main-thread Accessibility IPC** — slow third-party apps never freeze Luma's UI.
- **Keychain-protected API keys** — BYOK secrets are stored under `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and never written to `UserDefaults` or logs.
- **RAM-only session history & non-PII diagnostics** — history clears on quit; `OSLog` (`dev.local.ceviri`) records only event metadata and character counts, never selected or translated text.

---

## Build, Test & Install

### Requirements
- **macOS 15.0+** (Apple Translation framework)
- **Swift 6.0+** toolchain (Xcode or Apple Command Line Tools)

### Run Verification Checks
```sh
swift run Ceviri --self-test
```
> If full **Xcode** is installed, you can also run the `XCTest` suite (`Tests/CeviriTests/LumaTests.swift`) directly via:
> ```sh
> swift test
> ```

### Build & Install to `~/Applications/Luma.app`
```sh
./Scripts/install-app.sh
```

### Optional: Persistent Local Code-Signing Certificate (Recommended)
Ad-hoc builds change binary hash on every rebuild, causing macOS to invalidate Accessibility (`TCC`) trust. Create a one-time local signing identity so permissions survive future rebuilds:
```sh
./Scripts/setup-local-cert.sh
```
Follow the printed one-time Keychain Access trust step (**Code Signing → Always Trust**), then re-run `./Scripts/install-app.sh`.

---

## macOS Permissions

| Permission | Required For | Notes |
| --- | --- | --- |
| **Accessibility** | Reading selected text across apps & PDF copy fallback | Grant to `/Users/<you>/Applications/Luma.app` in *System Settings → Privacy & Security → Accessibility* |
| **Screen Recording** | **Screen Region OCR** (`Ekrandan alan çevir`) | Prompted only if you trigger region OCR |

---

## Project Structure

```text
.
├── Package.swift                        # SwiftPM targets: CeviriCore, Ceviri, CeviriTests
├── Scripts/
│   ├── Info.plist                       # Bundle & macOS Services metadata
│   ├── build-app.sh                     # Release build + auto cert/ad-hoc codesign
│   ├── install-app.sh                   # Installs ~/Applications/Luma.app & archives backups
│   ├── setup-local-cert.sh              # One-time local Code Signing certificate helper
│   └── make-logo.swift                  # Vector-to-iconset asset generator
├── Sources/
│   ├── CeviriMain/Entry.swift           # Executable @main entry point
│   └── Ceviri/
│       ├── App.swift                    # AppDelegate, monitors, compact/full window lifecycle
│       ├── BackgroundAXWorker.swift     # Off-main-thread serial AXUIElement reader
│       ├── SystemIntegration.swift      # AX helpers, GlobalHotKey, Shortcut, CopySelection
│       ├── SelectionSnapshot.swift      # Window-isolated snapshots, gestures, non-PII OSLog
│       ├── LanguageIntelligence.swift   # NLLanguageRecognizer & 16-language catalog
│       ├── TextCleaner.swift            # PDF hyphenation & line-break normalizer
│       ├── AppFilter.swift              # Per-app auto-popup exclusion store
│       ├── TranslationEngines.swift     # DeepL, OpenAI, Gemini, Ollama + KeychainStore
│       ├── SpeechAndDictionary.swift    # Lazy AVSpeechSynthesizer & DCSCopyTextDefinition
│       ├── SessionHistory.swift         # RAM-only session history store & view
│       ├── CompactResultView.swift      # Auto-sizing compact reading card
│       ├── PanelView.swift              # Full translation panel & settings UI
│       ├── QuickActionView.swift        # Minimalist single-button selection pill
│       ├── ShortcutRecorder.swift       # Isolated AppKit global shortcut recorder
│       ├── ScreenTextReader.swift       # screencapture + Apple Vision OCR
│       ├── State.swift                  # ObservableObject app state & translation router
│       ├── Brand.swift                  # Logo & menu bar template icon loader
│       └── SelfCheck.swift              # Built-in self-tests & showcase renderer
├── Tests/CeviriTests/LumaTests.swift    # XCTest suite for core modules
├── Assets/                              # App icons & SVG/PNG brand marks
├── docs/images/                         # Showcase banner & native UI screenshots
├── KULLANIM.md                          # Turkish user guide
└── LICENSE                              # MIT License
```

---

## Author

Built by **Yusuf Emir Yolcu** ([@ylcemir1](https://github.com/ylcemir1)).
Licensed under the [MIT License](LICENSE).
