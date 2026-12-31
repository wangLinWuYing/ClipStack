<p align="center">
  <img src="ClipStack/Resources/AppIcon-1024.png" width="112" height="112" alt="ClipStack Icon" />
</p>

<h1 align="center">ClipStack</h1>

<p align="center">
  一款轻量、隐私优先、兼顾普通日常与高效键盘流的 macOS 原生剪贴板与截图编辑助手。<br/>
  属于 <a href="https://wanglinwuying.github.io/SuSuite/">素序 · SuSuite（1 + 4）</a> 开源永久免费生态，<strong>零第三方依赖</strong>，纯本地存储。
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

### 双条目文本差异对比（Diff）
在双栏窗口按 `⌘` 选中任意 2 条文本/代码/JSON，点击「对比差异」即可行级红绿高亮审阅增删变化，支持一键互换与复制统一 Diff：

<p align="center">
  <img src="docs/screenshots/diff-preview.png" alt="ClipStack 双条目 Diff 文本对比" width="880" />
</p>

### 存储空间与使用洞察（v2.0 Insights）
本地离线可视化分析截图/SQLite/富文本空间分布与最常复制来源应用，支持「大截图一键瘦身」、孤儿缓存清理与 SQLite `VACUUM` 碎片回收：

<p align="center">
  <img src="docs/screenshots/insights.png" alt="ClipStack 存储空间与使用洞察" width="680" />
</p>

### 悬浮快速粘贴面板 & 顺序粘贴栈
全局快捷键随时呼出，`1–9` 键盘直达粘贴，按 `Tab` 展开/收起迷你预览抽屉；开启「粘贴栈」连续复制多段内容，直接用全局快捷键 `⌘⇧B` 盲打按序粘贴：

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

## 核心特性（v2.5.0）

### 0. 大众日常开箱即用亮点（Wave 9–11 新增）
- **截图「一秒自动打码隐私」**：离线调用 Apple Vision 识别截图中的手机号、邮箱、18 位身份证号、银行卡、金额与 API 密钥，一键批量马赛克（支持 `⌘Z` 撤销）。
- **社媒套壳、多图拼接与批注工具**：支持红框、箭头（拖拽实时预览）、文字批注、编号步骤圈 ①②③；一键套素瓷/山湖/暖柿/墨砚四色外框，支持 **3:4 小红书** 与 **2.35:1 公众号头图** 画布及底部落款水印；列表多选 2–6 张图一键「拼成长图」或「并排对比」。
- **中文日常三键洗稿**：在 `⌘K` 与右键菜单置顶「去 PDF / 网页硬断行」「文本一键隐私脱敏（手机号/邮箱/身份证自动打星号）」「规范中英数字间距」。
- **列表 / 卡片流双视图 & 常用信息卡**：内置收货地址、发票抬头等日常信息卡模板，支持 `{今天}/{明天}/{星期}/{时间}/{剪贴板}` 动态变量与一键同步至 `iCloud 云盘 / SuSuite / ClipStack-Cards/`；支持一键「存为墨写灵感资料卡（`markwrite://card`）」。

### 1. 多类型捕获与智能解析（纯本地离线）
- **富文本与纯文本双保真**：自动捕获并落盘保存 RTF / HTML 富文本格式；`↩` 原样保留格式粘贴，`⇧↩` 剥离格式粘贴纯文本。
- **代码语法高亮、Markdown 渲染 & 双条目 Diff 对比**：零依赖轻量语法着色（Swift / JS / Python / SQL / JSON）搭配行号视图；Markdown 支持「原文 / 渲染视图」切换；选中 2 条记录支持行级红绿 **Diff 文本对比**；预览区支持直接编辑文本并插入动态模板占位符。
- **开发者小助手**：自动识别 **Unix 时间戳**（秒/毫秒，一键复制本地时间与 UTC ISO）与 **JWT Token**（离线解码 Header / Payload 与过期状态）。
- **二维码双向能力、截图打码/裁剪 & AirDrop 原生分享**：
  - 文本 / 链接预览区一键调用 `CoreImage` 生成高清二维码供手机扫码，或通过 `NSSharingServicePicker` 一键 **AirDrop** / 分享到备忘录与邮件；
  - 截图自动调用 `Vision` 离线识别中英文文字（OCR）与二维码/条码内容，内置纯原生 `CoreImage/CoreGraphics` **马赛克打码、高斯模糊与快速裁剪编辑器**（支持撤销与复制/覆盖保存），支持 1:1 原始像素缩放、另存为 PNG/JPEG 以及超大截图压缩保护。
- **网页链接 / 文件 / 多格式色值**：自动净化链接里的 `utm_*` / `spm` / `fbclid` 等跟踪参数并支持一键打开；文件支持访达定位与 `Space` 原生 Quick Look；色值一键复制 `HEX` / `RGB` / `HSL` / `SwiftUI` / `NSColor`。

### 2. 极速键盘流、`⌘K` 动作面板、屏幕贴图与桌面小组件
- **双模式窗口、Tab 预览抽屉与 `⌘K` 命令动作面板**：毛玻璃悬浮快速粘贴面板（默认 `⌘⇧V`，支持「屏幕居中 / 跟随鼠标光标附近」与 `Tab` 展开迷你预览抽屉）+ 双栏历史管理窗口；任意界面按 `⌘K` 呼出 Raycast 风格命令面板，模糊搜索执行粘贴、贴图、OCR、加密、文本转换与脚本管道；首次启动自带 3 步原生引导页。
- **贴在屏幕上（Pin to Screen 置顶浮窗）**：任意截图、代码片段、文本或色值卡片均可一键贴为系统级置顶悬浮窗（支持多窗并存、透明度 +/- 调节、拖拽缩放、快捷复制与 `Esc`/双击关闭）。
- **macOS 桌面 / 通知中心小组件（WidgetKit）**：内置原生 `ClipStackWidgetExtension`（支持 Small / Medium / Large 尺寸），在桌面与通知中心实时展示最近剪贴板记录，点击条目通过 `clipstack://copy?id=` 静默复制并弹出毛玻璃 HUD 反馈。
- **顺序粘贴栈（Paste Stack）**：开启录制后连续复制多条记录自动入栈，支持 FIFO/LIFO 切换，通过全局快捷键（默认 `⌘⇧B`）无需打开面板即可盲打按序粘贴。
- **自定义分组标签栏（Pinboards）、动态短语 & 原地自动展开**：为条目设置触发别名与分组标签，在历史窗口顶部自动生成可一键切换（`⌘1–5`）的分组标签栏；支持 `{{date}}`、`{{time}}`、`{{datetime}}`、`{{uuid}}`、`{{clipboard}}` 动态占位符，并可选开启**全局短语原地自动展开**（在任意应用输入 `;email` + 空格即自动替换）。
- **极客搜索语法、批量多选 & 拖拽输出**：搜索框支持 `app:xcode`、`type:image`、`group:swift`、`is:fav`、`is:locked`、`is:burn`、`has:ocr`、`has:qr` 组合过滤；支持 `⌘` / `⇧` 多选合并粘贴/Diff 对比、`⌘D` 收藏、`⌘⌫` 删除、悬停多行预览与拖拽输出。

### 3. 隐私防护、存储空间洞察与万条级 SQLite 底座
- **存储空间洞察与一键瘦身（Insights）**：独立洞察窗口可视化展示总磁盘占用、截图/SQLite/富文本占比、最常复制来源应用柱状图与 Top 10 最大截图排行，支持一键压缩历史大截图、扫描清理孤儿文件并执行 SQLite `WAL checkpoint + VACUUM`。
- **SQLite3 + FTS5 增量引擎**：基于 macOS 内置 `libsqlite3` 实现 O(1) 增量事务写入与毫秒级检索（最高 10,000 条），配合 `ImageIO` 缩略图降采样缓存保持极低内存占用。
- **Touch ID 加密保险箱 & 隐私防火墙**：支持将敏感收藏用 **AES-256-GCM** 加密落盘（明文不落盘、**Touch ID / 系统密码**解锁、粘贴后 30 秒自动清空剪贴板）与**阅后即焚**；配合密码管理器 `Concealed` / `Transient` 过滤、应用黑名单、可自定义正则的 **Secret Guard**、URL 跟踪参数净化与隐身暂停监听。
- **开放联动、Shell 脚本管道与可选本地 AI**：
  - 原生 `AppIntents` 快捷指令集成 + `clipstack://` URL Scheme（`open` / `quick` / `search?q=` / `copy?id=` / `insights` / `paste-next` / `pause?minutes=` / `resume` / `settings`）；
  - 内置**自定义 Shell / CLI 转换脚本管道**（stdin/stdout 接入 `sort`/`jq`/自定义脚本）以及可选开启的纯 `URLSession` 本地 **Ollama** / OpenAI-compatible AI 快捷处理（默认关闭）；
  - 支持 iCloud Drive / 文件夹透明 JSON 短语同步、JSON 备份导入导出、按天自动过期清理、开机自启、GitHub Releases 在线检查更新与完整中英双语界面。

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
| `Tab` | 展开 / 收起快速面板右侧迷你预览抽屉 |
| `⌘ K` | 打开命令动作面板（Action Palette，模糊搜索全部动作） |
| `⌘ D` | 收藏 / 取消收藏当前选中项 |
| `⌘ ⌫` | 删除当前选中项（未编辑搜索框时） |
| `⌘ 1` – `5` | 切换双栏窗口顶部分组标签栏（Pinboards） |
| `⌘` / `⇧` + 点击 | 双栏历史窗口批量多选（支持合并粘贴/批量删除） |
| `Esc` | 关闭当前窗口 |
| `⌘ ,` | 打开设置窗口 |

---

## 安装与构建

### 使用 Homebrew 安装（推荐）

```bash
brew install --cask wangLinWuYing/tap/clipstack
```

### 手动下载安装包

前往 [GitHub Releases](https://github.com/wangLinWuYing/ClipStack/releases/latest) 下载最新的 `ClipStack-v*.dmg` 或 `.zip`，将 `ClipStack.app` 拖入「应用程序」文件夹即可使用。

> 首次打开如遇未公证提示，可在终端执行 `xattr -dr com.apple.quarantine /Applications/ClipStack.app` 后再打开。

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
│   ├── StorageInsights.swift       # 存储空间统计、孤儿文件扫描与 Top 来源分析
│   ├── WidgetSnapshot.swift        # 主应用与 WidgetKit 共享快照模型
│   ├── UpdateChecker.swift         # 轻量 GitHub Releases 版本更新检查
│   └── L10n.swift                  # 中英双语本地化切换
├── ViewModels/
│   └── ClipboardStore.swift        # 监听、隐身暂停、隐私过滤、FTS5 检索、大截图瘦身与快照发布
├── Views/
│   ├── ClipboardPanelView.swift    # 快速浮窗与双栏管理主视图（时间分组/多选/筛选/⌘K 动作面板）
│   ├── ClipboardPreview.swift      # 右侧预览（编辑/模板/二维码/JWT/时间戳/OCR/打码裁剪/贴图）
│   ├── InsightsView.swift          # 存储空间与使用洞察窗口（一键瘦身与 SQLite VACUUM）
│   ├── PinWindowController.swift   # 贴在屏幕上（Pin to Screen）多窗口置顶悬浮管理器
│   ├── ActionPaletteView.swift     # Raycast 风格 ⌘K 模糊搜索命令面板
│   ├── OnboardingView.swift        # 首次启动 3 步原生引导页
│   ├── ImageEditorSheet.swift      # 截图马赛克打码 / 高斯模糊 / 交互裁剪编辑器
│   ├── PanelSearch.swift           # 自定义 NSTextField 搜索框与键盘/IME/Space/Tab/⌘K 交互
│   └── ClipStackSettings.swift     # 语言、自启、OCR、热键、隐私、保险箱、脚本、AI 与更新
└── Resources/
    ├── AppIcon.icns
    ├── AppIcon-1024.png
    └── AppIcon.iconset/
ClipStackWidget/
├── ClipStackWidget.swift           # macOS WidgetKit 桌面 / 通知中心小组件（Small/Medium/Large）
└── Info.plist
ClipStackTests/
└── ClipStackTests.swift            # 37 项覆盖存储、FTS5、洞察瘦身、小组件、保险箱、OCR/QR 等单元测试
packaging/
└── homebrew/clipstack.rb           # Homebrew Cask 打包模板
```

## 素序 · SuSuite 原生效率生态

ClipStack 是零依赖、纯本地 macOS 效率四件套 [素序 · SuSuite](https://wanglinwuying.github.io/SuSuite/)（[总览仓库](https://github.com/wangLinWuYing/SuSuite)）的捕获与素材中枢，单品完全独立可用，与其他三款原生应用组合时自动解锁联动与跨应用浅色/深色外观同步（严格遵守隐私红线：加密保险箱与阅后即焚条目绝不外发）：

| 应用 | 定位 | 与 ClipStack 的联动 |
| --- | --- | --- |
| **ClipStack**（当前） | 剪贴板历史 · OCR · 粘贴栈 | `⌘K` 直发待办或 MarkWrite 素材箱；支持 `clipstack://save-snippet` 接收外部短语 |
| [CalendarTodo](https://github.com/wangLinWuYing/CalendarTodo) | 屏幕边缘日程 · 待办 · 番茄钟 | 会前强提醒自动开启 ClipStack 隐身暂停（防共享屏幕社死）；支持剪贴板 NLP 转待办 |
| [MarkWrite](https://github.com/wangLinWuYing/MarkWrite) | 中文长篇 Markdown 写作 · EPUB | `⌘K` 一键追加素材至 `素材收集.md`；MarkWrite 选中句段一键收藏为 ClipStack 短语 |
| [ActivityLogger](https://github.com/wangLinWuYing/ActivityLogger) | 加密操作节奏 · 专注块 · 复盘 | 仅统计匿名剪贴板变化次数，绝不读取剪贴板原文 |

## License

本项目采用 [MIT License](LICENSE) 开源协议。
