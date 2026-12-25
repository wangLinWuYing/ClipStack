<p align="center">
  <img src="ClipStack/Resources/AppIcon-1024.png" width="112" height="112" alt="ClipStack Icon" />
</p>

<h1 align="center">ClipStack</h1>

<p align="center">
  一款轻量、键盘优先的 macOS 原生剪贴板历史管理工具。<br/>
  基于 SwiftUI + AppKit + Carbon 构建，零第三方依赖，纯本地存储。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0+-000000?logo=apple&logoColor=white" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-5.0-F05138?logo=swift&logoColor=white" alt="Swift 5" />
  <img src="https://img.shields.io/badge/Dependencies-0-2ea44f" alt="Zero Dependencies" />
</p>

---

## 核心特性

- **多类型内容自动捕获**：自动识别并记录**纯文本**、**图片**、**文件（支持多文件及访达定位）**以及**色值**（支持系统取色板颜色与 6 位 Hex 色值文本自动识别），同时记录来源应用名称与图标。
- **双模式窗口交互**：
  - **快速粘贴面板**：通过全局快捷键 `⌘⇧V` 随时呼出，毛玻璃悬浮浮窗，不抢占应用焦点、支持跨空间与全屏辅助显示，用完即走。
  - **双栏历史管理窗口**：点击菜单栏图标打开，左侧检索筛选、右侧完整预览（文本字数/字节统计、图片适应预览、文件访达定位、色块展示）。
- **键盘优先体验**：
  - 未编辑搜索框时按 `1–9` 直接粘贴前 9 条记录。
  - 直接键入任意字符即可自动聚焦搜索框（完整兼容中文等 IME 组合输入）。
  - 支持 `↑ / ↓` 选择、`↩` 粘贴、`⌘F` 聚焦搜索、`Esc` 关闭窗口。
- **多关键词智能检索**：支持按空格分词的多关键词匹配，不区分大小写、音标与全半角，支持按内容类型与「仅看收藏」快速过滤。
- **安全自动粘贴**：选择条目后自动切回上一个应用，并在确认剪贴板与前台焦点未被切换后模拟 `⌘V` 粘贴；未授予辅助功能权限时优雅降级为「复制并返回」。
- **菜单栏常驻与本地隐私**：以 `LSUIElement` 模式轻量常驻菜单栏（不占 Dock 位置），历史记录最多保存 200 条（超出上限时优先保留收藏），全部数据仅保存在本机。

## 快捷键

| 快捷键 | 功能 |
| --- | --- |
| `⌘ ⇧ V` | 显示 / 隐藏快速粘贴面板（全局） |
| `⌘ F` | 聚焦搜索框 |
| `↑` / `↓` | 上下选择历史记录 |
| `↩` 或双击 | 粘贴当前选中项（无权限时复制并返回） |
| `1` – `9` | 快速粘贴对应序号的记录（未编辑搜索框时） |
| `Esc` | 关闭当前窗口 |
| `⌘ ,` | 打开设置窗口 |

> **菜单栏操作**：左键点击菜单栏图标打开双栏历史窗口；右键（或 `⌃` + 左键）呼出快捷菜单。

## 系统要求

- **操作系统**：macOS 14.0 (Sonoma) 及以上
- **开发环境**：Xcode 15.0 及以上

## 构建与运行

### 使用 Xcode

1. 克隆仓库：
   ```bash
   git clone https://github.com/wangLinWuYing/ClipStack.git
   cd ClipStack
   ```
2. 用 Xcode 打开 `ClipStack.xcodeproj`。
3. 选择 `ClipStack` Scheme，按 `⌘R` 编译运行。

### 使用命令行构建

```bash
xcodebuild -project ClipStack.xcodeproj -scheme ClipStack -configuration Release build
```

## 权限说明

- **辅助功能权限（可选）**：仅用于实现选择记录后自动发送 `⌘V` 粘贴到上一个应用。可在应用的「设置 → 自动粘贴」中点击「请求权限…」前往系统设置授权；如不授权，仍可正常使用所有历史记录、预览与复制功能。

## 项目结构

```text
ClipStack/
├── ClipStackApp.swift              # SwiftUI 入口与设置菜单快捷键
├── AppDelegate.swift               # 菜单栏状态项、后台模式与生命周期管理
├── HotKeyCenter.swift              # Carbon 全局热键（⌘⇧V）及本地监听兜底
├── ClipboardPanelController.swift  # 快速面板、历史库窗口、设置窗口及前台应用追踪
├── Info.plist                      # 应用配置（LSUIElement、最低系统版本等）
├── Models/
│   └── ClipboardEntry.swift        # 剪贴板条目模型、类型定义与 NSColor Hex 扩展
├── ViewModels/
│   └── ClipboardStore.swift        # 剪贴板轮询、去重、搜索过滤、持久化与自动粘贴
├── Views/
│   ├── ClipboardPanelView.swift    # 快速浮窗与双栏历史管理共享主视图
│   ├── ClipboardPreview.swift      # 右侧详情预览与来源应用图标缓存
│   ├── PanelSearch.swift           # 自定义 NSTextField 搜索框与键盘/IME 交互处理
│   └── ClipStackSettings.swift     # 权限申请、快捷键说明与记录统计清理
└── Resources/
    ├── AppIcon.icns
    ├── AppIcon-1024.png
    └── AppIcon.iconset/
```
