# ClipStack · 剪贴叠

> **The offline clipboard history, info-card library, and screenshot studio of [SuSuite (1 + 4)](https://github.com/wangLinWuYing/SuSuite).**  
> Search every text, link, file, and screenshot you've ever copied — with on-device Vision OCR, 1-click privacy mosaic, social card beautifier, and encrypted vault. **100% local, MIT open-source, permanently free.**

[中文文档](README.md) · [SuSuite Portal](https://wanglinwuying.github.io/SuSuite/) · [Protocol Spec](https://github.com/wangLinWuYing/SuSuite/blob/main/PROTOCOL.md) · [Privacy](https://github.com/wangLinWuYing/SuSuite/blob/main/PRIVACY.md)

---

## Highlights

- **Quick Paste (`⌥ Space`) & Dual-Pane Library**: Instant fuzzy search, FIFO/LIFO paste stack, and categorized info cards (bank info, addresses, invoice headers, prompts).
- **Screenshot Studio & Offline Privacy Auto-Mosaic**: Beautify screenshots with 3:4 Xiaohongshu or 2.35:1 WeChat header canvases, draw arrows/highlights, stitch multiple screenshots into a long image, or auto-blur phones/IDs/emails/amounts/API keys completely offline via Apple Vision.
- **Everyday Chinese Prose Cleanup**: One-click unwrap PDF hard line breaks, redact PII in text, and normalize CJK–Latin spacing.
- **Privacy First**: Touch ID / Keychain encrypted vault, burn-after-paste items, password-manager exclusion, and automatic Incognito Mode when a CalendarTodo meeting starts.
- **SuSuite Integration**: Send edited PNG + OCR text straight to MarkWrite (`markwrite://append`), save excerpts as MarkWrite Creator Cards (`markwrite://card`), and filter clips by your active Personal Workbench project.

---

## Install (macOS 14+)

```bash
brew tap wangLinWuYing/tap
brew install --cask clipstack
```

Or download `ClipStack-*-macOS.zip` from [GitHub Releases](https://github.com/wangLinWuYing/ClipStack/releases).

---

## Build & Test

```bash
xcodebuild test -project ClipStack.xcodeproj -scheme ClipStack -configuration Debug -derivedDataPath /tmp/clipstack-dd CODE_SIGNING_ALLOWED=NO
```

---

## License

MIT © [wangLinWuYing](https://github.com/wangLinWuYing)
