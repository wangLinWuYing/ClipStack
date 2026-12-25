<p align="center">
  <img src="ClipStack/Resources/AppIcon-1024.png" width="112" height="112" alt="ClipStack Icon" />
</p>

<h1 align="center">ClipStack</h1>

<p align="center">
  一款轻量、隐私、键盘优先的 macOS 原生剪贴板历史管理工具。<br/>
  基于 SwiftUI + AppKit + Carbon + Vision + CoreImage + AppIntents + SQLite3 (FTS5) 构建，<strong>零第三方依赖</strong>，纯本地存储。
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README_EN.md">English</a>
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

## 界面预览

### 双栏历史管理窗口
按「今天 / 昨天 / 本周 / 更早」分组，支持来源应用与类型筛选、批量多选、常用短语别名、代码行号预览、在线编辑与一键转换：

<p align="center">
  <img src="docs/screenshots/library.png" alt="ClipStack 双栏历史管理窗口" width="880" />
</p>

### 悬浮快速粘贴面板 & 顺序粘贴栈
全局快捷键随时呼出，`1–9` 键盘直达粘贴；开启「粘贴栈」连续复制多段内容，直接用全局快捷键 `⌘⇧B` 盲打按序粘贴：

<p align="center">
  <img src="docs/screenshots/quick-panel.png" alt="ClipStack 快速粘贴面板" width="720" />
</p>

<details>
<summary>查看设置窗口截图（语言 / 开机自启 / 离线 OCR / 自定义热键 / 隐私黑名单 / SQLite 存储 / 短语同步 / 检查更新）</summary>
<p align="center">
  <img src="docs/screenshots/settings.png" alt="ClipStack 设置窗口" width="520" />
</p>
</details>

---

## 核心特性

### 1. 多类型捕获与开发者智能解析（纯本地离线）
- **富文本与纯文本双保真**：自动捕获并落盘保存 RTF / HTML 富文本格式；`↩` 原样保留格式粘贴，`⇧↩` 剥离格式粘贴纯文本。
- **代码片段与内联编辑**：自动识别代码并以等宽行号视图呈现；预览区支持直接编辑修改文本并插入动态模板占位符。
- **开发者小助手**：自动识别 **Unix 时间戳**（秒/毫秒，一键复制本地时间与 UTC ISO）与 **JWT Token**（离线解码 Header / Payload 与过期状态）。
- **二维码双向能力**：
  - 文本 / 链接预览区一键调用 `CoreImage` 生成高清二维码供手机扫码；
  - 截图自动调用 `Vision` 离线识别中英文文字（OCR）与二维码/条码内容，全部写入全文搜索索引。
- **网页链接 / 文件 / 多格式色值**：链接支持一键浏览器打开；文件支持访达定位与 `Space` 原生 Quick Look；色值一键复制 `HEX` / `RGB` / `HSL` / `SwiftUI` / `NSColor`。

### 2. 极速键盘流与高效粘贴
- **双模式窗口**：毛玻璃悬浮快速粘贴面板（默认 `⌘⇧V`）+ 双栏历史管理窗口，不抢占应用焦点、跨空间与全屏辅助显示。
- **顺序粘贴栈（Paste Stack）**：开启录制后连续复制多条记录自动入栈，支持 FIFO/LIFO 切换，通过全局快捷键（默认 `⌘⇧B`）无需打开面板即可依次出栈粘贴。
- **动态常用短语（Snippets）**：为条目设置触发别名与分组标签，支持 `{{date}}`、`{{time}}`、`{{datetime}}`、`{{uuid}}`、`{{clipboard}}` 动态占位符，搜索别名置顶命中。
- **批量多选 & 拖拽输出**：支持 `⌘` / `⇧` 多选后一键合并粘贴（换行/空格/逗号）、批量入栈或删除；支持直接将条目拖拽到 Finder、Xcode、微信等应用。

### 3. macOS 生态与万条级本地底座
- **SQLite3 + FTS5 全文检索引擎**：基于 macOS 内置 `libsqlite3`，自动从旧版 JSON/UserDefaults 迁移，支持最高 10,000 条记录与毫秒级检索，配合 `ImageIO` 缩略图降采样缓存保持极低内存占用。
- **隐私保护与隐身模式**：自动过滤密码管理器 `Concealed` / `Transient` 剪贴板类型、自定义应用黑名单，以及菜单栏一键「暂停监听（5/15 分钟或手动恢复）」。
- **快捷指令（AppIntents）**：原生接入 macOS Shortcuts，支持「获取最新剪贴板」「搜索历史」「保存常用短语」。
- **短语同步与备份**：支持通过 iCloud Drive 或任意本地同步文件夹以透明 JSON 双向合并收藏/短语，同时支持手动 JSON 导出/导入与自动按天过期清理。
- **开机自启与在线检查更新**：接入 `SMAppService` 开机自启，设置页内置轻量 GitHub Releases 版本更新检查，支持简体中文 / English 切换。

---

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘ ⇧ V`（可自定义） | 显示 / 隐藏快速粘贴面板（全局） |
| `⌘ ⇧ B`（可自定义） | 粘贴栈依次出栈粘贴下一条（全局） |
| `⌘ F` | 聚焦搜索框 |
| `↑` / `↓` | 上下选择历史记录 |
| `↩` 或双击 | 粘贴当前选中项（保留富文本格式） |
| `⇧ ↩` | 纯文本粘贴当前选中项（剥离格式） |
| `1` – `9` | 快速粘贴对应序号的记录（未编辑搜索框时） |
| `Space` | 快速预览图片 / 文件（双栏历史窗口中未编辑搜索框时） |
| `⌘` / `⇧` + 点击 | 双栏历史窗口批量多选（支持合并粘贴/批量删除） |
| `Esc` | 关闭当前窗口 |
| `⌘ ,` | 打开设置窗口 |

---

## 安装与构建

### 下载安装包（推荐）

前往 [GitHub Releases](https://github.com/wangLinWuYing/ClipStack/releases/latest) 下载最新的 `ClipStack-v*.dmg` 或 `.zip`，将 `ClipStack.app` 拖入「应用程序」文件夹即可使用。

> 首次打开如遇未公证提示，可在终端执行 `xattr -dr com.apple.quarantine /Applications/ClipStack.app` 后再打开。

### Homebrew Cask 模板

仓库内置了开箱即用的 Cask 定义文件 [packaging/homebrew/clipstack.rb](packaging/homebrew/clipstack.rb)，可直接放入任意 Homebrew Tap 中安装使用。

### 从源码构建与测试

- **系统要求**：macOS 14.0 (Sonoma) 及以上，Xcode 15.0 及以上。

```bash
git clone https://github.com/wangLinWuYing/ClipStack.git
cd ClipStack

# 运行单元测试
xcodebuild test -project ClipStack.xcodeproj -scheme ClipStack -configuration Debug CODE_SIGNING_ALLOWED=NO

# 构建 Release 版本
xcodebuild build -project ClipStack.xcodeproj -scheme ClipStack -configuration Release CODE_SIGNING_ALLOWED=NO
```

---

## 权限说明

- **辅助功能权限（可选）**：仅用于选择记录后自动发送 `⌘V` 粘贴到上一个应用。可在应用的「设置 → 自动粘贴」中点击「请求权限…」前往系统设置授权；如不授权，仍可正常使用所有历史记录、预览、拖拽与复制功能。

---

## 项目结构

```text
ClipStack/
├── ClipStackApp.swift              # SwiftUI 入口与设置菜单快捷键
├── AppDelegate.swift               # 菜单栏状态项、隐身暂停菜单、双全局热键与粘贴栈控制
├── HotKeyCenter.swift              # Carbon 多槽位全局热键（快速面板 + 粘贴栈出栈）
├── ClipboardPanelController.swift  # 快速面板、历史库窗口、设置窗口及前台应用追踪
├── Info.plist                      # 应用配置（LSUIElement、最低系统版本等）
├── Models/
│   ├── ClipboardEntry.swift        # 剪贴板条目模型（富文本/链接/短语/OCR/条码/缩略图/拖拽）
│   ├── ClipboardDatabase.swift     # 系统原生 SQLite3 + FTS5 全文索引引擎
│   ├── ClipboardStorage.swift      # Application Support 落盘、ImageIO 缩略图与自动迁移
│   ├── HotKeyShortcut.swift        # 自定义全局快捷键模型与 Carbon 修饰键映射
│   ├── TextTransformer.swift       # 文本转换、动态短语模板展开、URL/代码/多格式色值
│   ├── SmartContentInspector.swift # 离线 Unix 时间戳、JWT 解码与 CoreImage 二维码生成
│   ├── ImageOCR.swift              # 基于 Vision 的离线 OCR 文字识别与二维码/条码检测
│   ├── QuickLookCoordinator.swift  # 原生 QLPreviewPanel 快速预览协调器
│   ├── SnippetSyncManager.swift    # iCloud Drive / 文件夹透明 JSON 短语双向同步
│   ├── ClipStackIntents.swift      # 原生 AppIntents（macOS 快捷指令集成）
│   ├── UpdateChecker.swift         # 轻量 GitHub Releases 版本更新检查
│   └── L10n.swift                  # 中英双语本地化切换
├── ViewModels/
│   └── ClipboardStore.swift        # 监听、隐身暂停、隐私过滤、FTS5 检索、过期清理与备份
├── Views/
│   ├── ClipboardPanelView.swift    # 快速浮窗与双栏管理主视图（时间分组/多选/筛选/拖拽）
│   ├── ClipboardPreview.swift      # 右侧预览（编辑/模板/二维码/JWT/时间戳/OCR/多格式色值）
│   ├── PanelSearch.swift           # 自定义 NSTextField 搜索框与键盘/IME/Space 交互
│   └── ClipStackSettings.swift     # 语言、自启、OCR、热键、黑名单、SQLite 存储、同步与更新
└── Resources/
    ├── AppIcon.icns
    ├── AppIcon-1024.png
    └── AppIcon.iconset/
ClipStackTests/
└── ClipStackTests.swift            # 20 项覆盖存储、FTS5、隐私、同步、OCR/QR、转换等单元测试
packaging/
└── homebrew/clipstack.rb           # Homebrew Cask 打包模板
```

## License

本项目采用 [MIT License](LICENSE) 开源协议。
