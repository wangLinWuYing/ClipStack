# Changelog · ClipStack（剪贴叠）

All notable changes to ClipStack are documented in this file.

## [2.5.1] - 2027-01-01 (Upcoming / main)
### Added
- **Workbench Project Context Sync (`project.activated`)**: Automatically surfaces a quiet Workbench project chip in Quick Paste & Library; 1-click jumps to matching info-card groups or filters related clips.
- **One-Click「送墨写配图」in Image Editor**: Send an annotated/beautiﬁed PNG + offline OCR caption directly into MarkWrite via `markwrite://append`.
- **Three Everyday Chinese Prose Transforms**: Unwrap PDF hard line breaks (`unwrapParagraphs`), mask phone/ID/email/card PII (`redactPII`), and normalize CJK–Latin spacing (`normalizeSpacing`).

### Changed
- **Image Editor Polish**: Wider `880×580` canvas layout with `⌘Z` undo, `Esc` dismiss, and `↩` copy shortcuts.
- **Mainstream Simplification**: Localized `⌘K` action palette, hid invalid text diff when 2 images are selected, and tucked regex auto-transform rules under Expert Mode.

## [2.5.0] - 2026-12-31
### Added
- **Offline Vision Auto-Mosaic（「自动打码隐私」）**: Detects Chinese mobile numbers, 18-digit IDs, emails, bank cards, `¥/$` amounts, and API keys on-device and blurs them in one click.
- **Social Aspect Canvases & Watermark**: Export 3:4 Xiaohongshu cards and 2.35:1 WeChat header banners with optional subtle bottom signature.
- **Multi-Image Stitching**: Batch-select 2–6 images to stitch vertically（「拼成长图」）or side-by-side（「并排对比」）.
- **Live Arrow Vector Preview & `⌘K` Direct Image Edit**: Plus 1-click「存为墨写灵感资料卡」(`markwrite://card`).

## [2.4.0] - 2026-12-30
### Added
- **SuSuite (`1 + 4`) Local Protocol**: Auto-incognito during CalendarTodo meetings & focus blocks, scene presets, and cross-app theme sync.
- **Starter Info Cards**: One-click common info-card seeding and iCloud folder sync.
