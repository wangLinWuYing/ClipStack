<p align="center">
  <img src="ClipStack/Resources/AppIcon-1024.png" width="112" height="112" alt="ClipStack Icon" />
</p>

<h1 align="center">ClipStack</h1>

<p align="center">
  A lightweight, privacy-first, keyboard-driven native macOS clipboard manager.<br/>
  Built with SwiftUI, AppKit, WidgetKit, Carbon, Vision, CoreImage, AppIntents & SQLite3 (FTS5) — <strong>zero third-party dependencies</strong>, 100% local storage.
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0+-000000?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-5.0-F05138?logo=swift&logoColor=white" alt="Swift 5" />
  <img src="https://img.shields.io/badge/Dependencies-0-2ea44f" alt="Zero Dependencies" />
  <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
  <a href="https://github.com/wangLinWuYing/ClipStack/releases/latest">
    <img src="https://img.shields.io/github/v/release/wangLinWuYing/ClipStack?label=Release" alt="Latest Release" />
  </a>
</p>

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/library.png" alt="ClipStack Dual-Pane Library" width="880" />
</p>

<p align="center">
  <img src="docs/screenshots/insights.png" alt="ClipStack Storage & Usage Insights" width="680" />
</p>

<p align="center">
  <img src="docs/screenshots/quick-panel.png" alt="ClipStack Quick Paste Panel & Paste Stack" width="720" />
</p>

---

## Highlights

- **Storage Insights & One-Click Optimization (v2.0)**: Visual disk breakdown (Images / SQLite+FTS5 / Rich Text), Top Source Apps chart, Top 10 largest screenshots list, one-click large screenshot compression, orphan file cleanup, and SQLite `VACUUM`.
- **macOS Desktop / Notification Center Widget (WidgetKit)**: Native Small / Medium / Large widgets displaying recent clips with click-to-copy via `clipstack://copy?id=<uuid>` and frosted HUD confirmation.
- **Pin to Screen, `⌘K` Action Palette & First-Launch Onboarding**: Float any screenshot, code block, note, or color card always-on-top with opacity controls; press `⌘K` for a fuzzy-searchable command palette covering all actions.
- **Rich & Multi-Type Capture**: Captures plain text, RTF/HTML rich text (`↩` preserves formatting, `⇧↩` pastes stripped plain text), URLs, images, files, and colors (`HEX`, `RGB`, `HSL`, `SwiftUI`, `NSColor`).
- **Offline Vision OCR & QR Tools**: Extracts text and QR/barcodes from screenshots offline via Apple's `Vision` framework for full-text search, and generates scannable QR codes from any text/link via `CoreImage`.
- **Developer Smart Preview, Diff, Image Redaction & AirDrop**: Built-in syntax highlighting, Markdown render toggle, two-item **line-level Text Diff**, interactive **Mosaic / Gaussian Blur / Crop** screenshot editor (`CoreImage`/`CoreGraphics`), 1:1 zoom & Save As, Unix timestamp & JWT decoding, and native AirDrop share.
- **Touch ID Encrypted Vault, Secret Guard & Auto-Rules**: Lock sensitive items with **AES-256-GCM + Touch ID** (auto-clear clipboard after paste) and **Burn-After-Paste**; blocks leaked API keys (`sk-`, `ghp_`, `AKIA`), PEM keys & custom regexes; strips URL trackers.
- **Paste Stack, Pinboards, Geek Search & Inline Snippet Expander**: Global sequential paste (`⌘⇧B`) with HUD, `Tab` preview drawer, structured search directives (`app:`, `type:`, `group:`, `is:fav`, `is:locked`, `has:ocr`), and optional **TextExpander-style inline snippet expansion** (`;alias` + Space).
- **SQLite3 + FTS5 10k-Scale Engine, Shell Scripts & Open Automation**: O(1) incremental SQLite writes benchmarked at 10,000 entries, custom `/bin/zsh` transform scripts, `clipstack://` URL Scheme, native `AppIntents` Shortcuts, optional local Ollama / OpenAI-compatible AI transforms, folder sync, and full Chinese / English UI.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘ ⇧ V` *(customizable)* | Toggle floating Quick Panel (global) |
| `⌘ ⇧ B` *(customizable)* | Paste next item from Paste Stack (global) |
| `⌘ F` | Focus search field |
| `↑` / `↓` | Navigate history |
| `↩` or Double-click | Paste selected entry (preserving rich text) |
| `⇧ ↩` | Paste selected entry as plain text |
| `1` – `9` | Instant paste top 9 entries (when not editing search) |
| `Space` | Quick Look preview for files & images (Library window) |
| `Tab` | Toggle Quick Panel mini preview drawer |
| `⌘ K` | Open fuzzy-searchable Action Palette |
| `⌘ D` | Favorite / unfavorite selected entry |
| `⌘ ⌫` | Delete selected entry (when not typing) |
| `⌘ 1` – `5` | Switch Pinboard group tabs |
| `⌘` / `⇧` + Click | Multi-select for merge-paste, batch stack, or batch delete |
| `Esc` | Dismiss window |
| `⌘ ,` | Open Settings |

## Installation & Build

```bash
brew install --cask wangLinWuYing/tap/clipstack
```

Or download the latest `ClipStack-v*.dmg` / `.zip` directly from [GitHub Releases](https://github.com/wangLinWuYing/ClipStack/releases/latest).

```bash
git clone https://github.com/wangLinWuYing/ClipStack.git
cd ClipStack
xcodebuild test -project ClipStack.xcodeproj -scheme ClipStack -configuration Debug CODE_SIGNING_ALLOWED=NO
xcodebuild build -project ClipStack.xcodeproj -scheme ClipStack -configuration Release CODE_SIGNING_ALLOWED=NO
```

**Requirements**: macOS 14.0 (Sonoma)+, Xcode 15.0+.

## License

[MIT License](LICENSE)
