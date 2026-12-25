<p align="center">
  <img src="ClipStack/Resources/AppIcon-1024.png" width="112" height="112" alt="ClipStack Icon" />
</p>

<h1 align="center">ClipStack</h1>

<p align="center">
  一款轻量、隐私、键盘优先的 macOS 原生剪贴板历史管理工具。<br/>
  基于 SwiftUI + AppKit + Carbon + Vision 构建，零第三方依赖，纯本地存储。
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
按「今天 / 昨天 / 本周 / 更早」分组，支持来源应用与类型筛选、常用短语别名、代码行号预览与一键转换：

<p align="center">
  <img src="docs/screenshots/library.png" alt="ClipStack 双栏历史管理窗口" width="880" />
</p>

### 悬浮快速粘贴面板 & 顺序粘贴栈
全局快捷键随时呼出，`1–9` 键盘直达粘贴，开启「粘贴栈」即可连续复制、按序粘贴：

<p align="center">
  <img src="docs/screenshots/quick-panel.png" alt="ClipStack 快速粘贴面板" width="720" />
</p>

<details>
<summary>查看设置窗口截图（开机自启 / 离线 OCR / 自定义热键 / 隐私黑名单）</summary>
<p align="center">
  <img src="docs/screenshots/settings.png" alt="ClipStack 设置窗口" width="520" />
</p>
</details>

---

## 核心特性

### 1. 多类型智能捕获与预览
- **纯文本与代码片段**：自动识别代码结构，以等宽字体与行号代码块呈现。
- **网页链接**：自动归类 `http/https` 链接，预览区展示域名并支持一键在浏览器打开。
- **图片与离线 OCR**：图片独立落盘缓存，自动调用系统 `Vision` 框架在本地识别中英文文字，支持**直接搜索截图里的文字**与一键提取复制。
- **文件**：支持多文件记录、访达一键定位以及原生 Quick Look 快速预览。
- **色值与多格式转换**：支持系统取色板颜色与 6 位 Hex 色值文本识别，预览区一键复制 `HEX`、`RGB`、`HSL`、`SwiftUI Color`、`NSColor` 五种格式。

### 2. 极速键盘流与双模式窗口
- **毛玻璃快速粘贴面板**：通过可自定义的全局快捷键（默认 `⌘⇧V`）随时呼出，不抢占应用焦点、支持跨空间与全屏辅助显示。
- **双栏历史管理窗口**：左侧支持按**今天 / 昨天 / 本周 / 更早**时间分组、按类型/来源应用/收藏筛选，右侧提供完整详情预览与操作。
- **无痛键盘操作**：未编辑搜索框时按 `1–9` 直达粘贴，直接键入任意字符自动聚焦搜索（完整兼容中文等 IME 组合输入），支持 `⇧↩` 纯文本粘贴、`Space` 触发 Quick Look。
- **直接拖拽输出**：支持从列表或预览区直接将图片、文件、链接、文本拖拽到 Finder、Xcode、微信、邮件等其他应用。

### 3. 效率工具与常用短语
- **顺序粘贴栈（Paste Stack）**：开启录制后连续复制多段内容并自动入栈，支持「先进先出 / 后进先出」切换，依次粘贴搬运表单与多段数据。
- **快捷文本转换**：内置去除首尾空白、合并单行、大小写转换、JSON 格式化/压缩、URL 编解码、Base64 编解码。
- **常用短语（Snippets）**：为任意条目设置触发别名与分组标签，自动收藏保留，搜索别名时精准置顶命中。

### 4. 本地隐私与轻量架构
- **敏感内容与黑名单保护**：自动跳过密码管理器标记的 `Concealed` / `Transient` 剪贴板类型，内置 1Password、钥匙串访问、Bitwarden 等默认忽略列表并支持自定义增删。
- **独立磁盘存储**：元数据与 PNG 图片拆分保存在 `~/Library/Application Support/ClipStack/`，支持自动迁移旧版数据、最高 2000 条历史上限（收藏不参与淘汰），删除或淘汰时自动清理图片文件。
- **系统级原生体验**：支持 `SMAppService` 开机自动启动、安全回切原应用自动粘贴（无辅助功能权限时自动降级为「复制并返回」）。

---

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘ ⇧ V`（可自定义） | 显示 / 隐藏快速粘贴面板（全局） |
| `⌘ F` | 聚焦搜索框 |
| `↑` / `↓` | 上下选择历史记录 |
| `↩` 或双击 | 粘贴当前选中项（无权限时复制并返回） |
| `⇧ ↩` | 纯文本粘贴当前选中项 |
| `1` – `9` | 快速粘贴对应序号的记录（未编辑搜索框时） |
| `Space` | 快速预览图片 / 文件（双栏历史窗口中未编辑搜索框时） |
| `Esc` | 关闭当前窗口 |
| `⌘ ,` | 打开设置窗口 |

> **菜单栏操作**：左键点击菜单栏图标打开双栏历史窗口；右键（或 `⌃` + 左键）呼出快捷菜单（包含粘贴栈快捷控制）。

---

## 系统要求

- **操作系统**：macOS 14.0 (Sonoma) 及以上
- **开发环境**：Xcode 15.0 及以上

## 安装与构建

### 下载安装包（推荐）

前往 [GitHub Releases](https://github.com/wangLinWuYing/ClipStack/releases/latest) 下载最新的 `ClipStack-v*.dmg` 或 `.zip`，将 `ClipStack.app` 拖入「应用程序」文件夹即可使用。

> 首次打开如遇未公证提示，可在终端执行 `xattr -dr com.apple.quarantine /Applications/ClipStack.app` 后再打开。

### 使用 Xcode 构建与测试

1. 克隆仓库：
   ```bash
   git clone https://github.com/wangLinWuYing/ClipStack.git
   cd ClipStack
   ```
2. 用 Xcode 打开 `ClipStack.xcodeproj`。
3. 选择 `ClipStack` Scheme，按 `⌘R` 编译运行，或按 `⌘U` 运行单元测试。

### 使用命令行

```bash
# 运行单元测试
xcodebuild test -project ClipStack.xcodeproj -scheme ClipStack -configuration Debug CODE_SIGNING_ALLOWED=NO

# 构建 Release 版本
xcodebuild build -project ClipStack.xcodeproj -scheme ClipStack -configuration Release CODE_SIGNING_ALLOWED=NO
```

### 发布版本（GitHub Actions）

推送形如 `v0.2.0` 的标签即可触发 [release.yml](.github/workflows/release.yml) 自动构建并发布 `.zip`、`.dmg` 及 `SHA256SUMS.txt` 到 GitHub Releases。

---

## 权限说明

- **辅助功能权限（可选）**：仅用于在选择记录后自动发送 `⌘V` 粘贴到上一个应用。可在应用的「设置 → 自动粘贴」中点击「请求权限…」前往系统设置授权；如不授权，仍可正常使用所有历史记录、预览、拖拽与复制功能。

---

## 项目结构

```text
ClipStack/
├── ClipStackApp.swift              # SwiftUI 入口与设置菜单快捷键
├── AppDelegate.swift               # 菜单栏状态项、后台模式、热键与粘贴栈菜单
├── HotKeyCenter.swift              # Carbon 全局热键（支持动态更新）及本地监听兜底
├── ClipboardPanelController.swift  # 快速面板、历史库窗口、设置窗口及前台应用追踪
├── Info.plist                      # 应用配置（LSUIElement、最低系统版本等）
├── Models/
│   ├── ClipboardEntry.swift        # 剪贴板条目模型（含链接/短语别名/OCR/拖拽提供器）
│   ├── ClipboardStorage.swift      # Application Support JSON + 独立 PNG 落盘与缓存
│   ├── HotKeyShortcut.swift        # 自定义全局快捷键模型与 Carbon 修饰键映射
│   ├── TextTransformer.swift       # 文本转换、URL/代码启发式识别与多格式色值转换
│   ├── ImageOCR.swift              # 基于 Vision 框架的本地离线图片文字识别
│   └── QuickLookCoordinator.swift  # 原生 QLPreviewPanel 快速预览协调器
├── ViewModels/
│   └── ClipboardStore.swift        # 轮询监听、隐私过滤、去重、搜索、粘贴栈与 OCR 调度
├── Views/
│   ├── ClipboardPanelView.swift    # 快速浮窗与双栏历史管理主视图（时间分组/应用筛选/拖拽）
│   ├── ClipboardPreview.swift      # 右侧详情预览（代码/链接/OCR/多格式色值/短语编辑）
│   ├── PanelSearch.swift           # 自定义 NSTextField 搜索框与键盘/IME/Space 交互
│   └── ClipStackSettings.swift     # 开机自启、OCR、热键录制、隐私黑名单与存储管理
└── Resources/
    ├── AppIcon.icns
    ├── AppIcon-1024.png
    └── AppIcon.iconset/
ClipStackTests/
└── ClipStackTests.swift            # 隐私、存储、去重、搜索、粘贴栈、转换与分组单元测试
```

## License

本项目采用 [MIT License](LICENSE) 开源协议。
