import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct ClipStackSettings: View {
    @ObservedObject var store: ClipboardStore
    var openInsights: (() -> Void)? = nil
    var openOnboarding: (() -> Void)? = nil
    @State private var confirmClear = false
    @State private var trusted = false
    @State private var launchAtLogin = false
    @State private var launchError: String?
    @State private var newExcludedApp = ""
    @State private var newSecretPattern = ""
    @State private var secretPatternError: String?
    @State private var newTrackingParam = ""
    @State private var newScriptName = ""
    @State private var newScriptCommand = ""
    @State private var diskUsage: Int64 = 0
    @State private var isVisible = false
    @State private var backupMessage: String?
    @State private var checkingUpdate = false
    @State private var updateResult: UpdateCheckResult?

    private var favorites: Int { store.entries.filter(\.isFavorite).count }

    var body: some View {
        Form {
            Section(L10n.text("通用", en: "General")) {
                Picker(L10n.text("界面语言", en: "Language"), selection: $store.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                Picker(L10n.text("外观主题", en: "Appearance"), selection: $store.themeMode) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                Picker(L10n.text("强调色", en: "Accent Color"), selection: $store.accentPalette) {
                    ForEach(AppAccentPalette.allCases) { palette in
                        Text(palette.title).tag(palette)
                    }
                }

                Picker(L10n.text("列表密度", en: "List Density"), selection: $store.listDensity) {
                    ForEach(ListDensity.allCases) { density in
                        Text(density.title).tag(density)
                    }
                }

                Picker(L10n.text("快速面板位置", en: "Quick Panel Position"), selection: $store.quickPanelPosition) {
                    ForEach(QuickPanelPosition.allCases) { pos in
                        Text(pos.title).tag(pos)
                    }
                }

                Toggle(isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                )) {
                    Label(L10n.text("开机自动启动", en: "Launch at Login"), systemImage: "power")
                    if let launchError {
                        Text(launchError).foregroundStyle(.orange)
                    } else {
                        Text(L10n.text("登录 macOS 时自动在菜单栏启动 ClipStack。", en: "Start ClipStack in the menu bar when you log in."))
                    }
                }

                Toggle(isOn: $store.enableImageOCR) {
                    Label(L10n.text("自动识别截图文字（离线 OCR）", en: "Offline Screenshot OCR"), systemImage: "text.viewfinder")
                    Text(L10n.text("使用系统 Vision 框架本地提取图片文字，支持直接搜索截图内容。", en: "Extract text and QR codes from images locally via Apple Vision."))
                }

                Toggle(isOn: $store.enableSoundFeedback) {
                    Label(L10n.text("操作音效反馈", en: "Sound Feedback"), systemImage: "speaker.wave.2")
                    Text(L10n.text("复制与粘贴栈出栈时播放轻柔的系统提示音。", en: "Play a subtle macOS system sound on copy and Paste Stack pop."))
                }

                Toggle(isOn: $store.expertMode) {
                    Label(L10n.text("开发者与专家模式", en: "Developer & Expert Mode"), systemImage: "wrench.and.screwdriver")
                    Text(L10n.text("默认隐藏 Shell 脚本管道、AI 接口等进阶配置，让日常使用保持清爽。", en: "Shows Shell script pipelines, custom AI endpoints, and power-user search directives."))
                }
            }

            Section(L10n.text("自动粘贴", en: "Auto-Paste")) {
                LabeledContent {
                    if trusted {
                        Label(L10n.text("已开启", en: "Enabled"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button(L10n.text("打开系统设置授权…", en: "Open Accessibility Settings…")) {
                            store.requestAccessibilityPermission()
                        }
                    }
                } label: {
                    Label(L10n.text("辅助功能权限", en: "Accessibility Permission"), systemImage: "accessibility")
                    Text(
                        trusted
                            ? L10n.text("已授权，选择记录后将自动粘贴回上一个应用。", en: "Granted. Selected items paste directly into the previous app.")
                            : L10n.text("未授权时仍可复制并按 ⌘V 粘贴。若更新后开关已打开但仍提示未授权，请在系统设置中点「-」移除后重新添加 ClipStack。", en: "Still copies without permission (press ⌘V). After an update, remove & re-add ClipStack in Accessibility if the toggle looks stuck.")
                    )
                }
            }

            Section(L10n.text("键盘快捷键", en: "Keyboard Shortcuts")) {
                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutRecorderButton(shortcut: $store.hotKeyShortcut)
                        if store.hotKeyShortcut != .default {
                            Button(L10n.text("恢复默认", en: "Reset")) { store.resetHotKey() }
                                .buttonStyle(.link)
                                .font(.callout)
                        }
                    }
                } label: {
                    Text(L10n.text("显示或隐藏快速面板", en: "Toggle Quick Panel"))
                    if !store.hotKeyRegistered {
                        Text(L10n.text("全局注册失败，请尝试其他组合键", en: "Global registration failed; try another shortcut")).foregroundStyle(.orange)
                    }
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutRecorderButton(shortcut: $store.stackHotKeyShortcut)
                        if store.stackHotKeyShortcut != .defaultPasteStack {
                            Button(L10n.text("恢复默认", en: "Reset")) { store.resetStackHotKey() }
                                .buttonStyle(.link)
                                .font(.callout)
                        }
                    }
                } label: {
                    Text(L10n.text("粘贴栈依次出栈（全局）", en: "Paste Next from Stack (Global)"))
                    if !store.stackHotKeyRegistered {
                        Text(L10n.text("全局注册失败，请尝试其他组合键", en: "Global registration failed; try another shortcut")).foregroundStyle(.orange)
                    }
                }
                LabeledContent(L10n.text("搜索", en: "Search"), value: "⌘ F")
                if store.expertMode {
                    LabeledContent(L10n.text("进阶搜索语法", en: "Search Directives"), value: "app:  type:  group:  is:fav  is:locked  has:ocr")
                }
                LabeledContent(L10n.text("选择记录", en: "Select Item"), value: "↑  ↓")
                LabeledContent(L10n.text("粘贴选中项", en: "Paste Selected"), value: "↩")
                LabeledContent(L10n.text("纯文本粘贴选中项", en: "Paste Plain Text"), value: "⇧ ↩")
                LabeledContent(L10n.text("快速粘贴（未编辑搜索框时）", en: "Quick Paste (when not typing)"), value: "1 – 9")
                LabeledContent(L10n.text("快速预览图片/文件（历史窗口）", en: "Quick Look Image/File"), value: "Space")
                LabeledContent(L10n.text("快速面板预览抽屉", en: "Quick Panel Preview Drawer"), value: "Tab")
                LabeledContent(L10n.text("打开命令动作面板（Action Palette）", en: "Open Action Palette"), value: "⌘ K")
                LabeledContent(L10n.text("收藏 / 取消收藏选中项", en: "Toggle Favorite"), value: "⌘ D")
                LabeledContent(L10n.text("删除选中项（未编辑搜索框时）", en: "Delete Selected Item"), value: "⌘ ⌫")
                LabeledContent(L10n.text("切换自定义分组标签栏", en: "Switch Pinboard Groups"), value: "⌘ 1 – 5")
                LabeledContent(L10n.text("关闭窗口", en: "Close Window"), value: "Esc")
            }

            Section(L10n.text("隐私保护", en: "Privacy")) {
                Toggle(isOn: $store.ignoreSensitivePasteboard) {
                    Label(L10n.text("忽略密码管理器与敏感内容", en: "Ignore Password Managers"), systemImage: "lock.shield")
                    Text(L10n.text("自动跳过 1Password、钥匙串等工具复制的私密密码，不写入历史。", en: "Automatically skips passwords copied from password managers."))
                }

                Toggle(isOn: $store.enableSecretGuard) {
                    Label(L10n.text("自动拦截密钥与私密凭据", en: "Block API Keys & Private Credentials"), systemImage: "key.slash")
                    Text(L10n.text("防止误将开发密钥或证书私钥存入剪贴板历史。", en: "Automatically blocks API keys and private key certificates."))
                }

                Picker(L10n.text("加密保险箱粘贴后自动清空剪贴板", en: "Vault Auto-Clear Clipboard"), selection: $store.vaultAutoClearSeconds) {
                    Text(L10n.text("不自动清空", en: "Disabled")).tag(0)
                    Text(L10n.text("15 秒后清空", en: "After 15s")).tag(15)
                    Text(L10n.text("30 秒后清空", en: "After 30s")).tag(30)
                    Text(L10n.text("60 秒后清空", en: "After 60s")).tag(60)
                }

                if store.expertMode {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.text("自定义敏感词正则规则（专家模式）", en: "Custom Secret Regex Patterns"))
                            .font(.subheadline)
                        HStack(spacing: 8) {
                            TextField(L10n.text("输入正则表达式（如 CORP_SECRET_[A-Z0-9]{12}）", en: "Regex pattern (e.g. CORP_SECRET_[A-Z0-9]{12})"), text: $newSecretPattern)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addCustomSecretRegex() }
                            Button(L10n.text("添加", en: "Add")) { addCustomSecretRegex() }
                                .disabled(newSecretPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        if let secretPatternError {
                            Text(secretPatternError).font(.caption).foregroundStyle(.orange)
                        }
                        if !store.customSecretPatterns.isEmpty {
                            FlowTags(items: store.customSecretPatterns) { pattern in
                                store.removeCustomSecretPattern(pattern)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("忽略以下应用")
                        Spacer()
                        Menu("从运行中添加") {
                            let apps = runningRegularApps()
                            if apps.isEmpty {
                                Text("没有可添加的应用")
                            } else {
                                ForEach(apps, id: \.self) { appName in
                                    Button(appName) { store.addExcludedApp(appName) }
                                }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        Button("恢复默认") { store.resetExcludedApps() }
                            .buttonStyle(.link)
                            .font(.callout)
                    }

                    HStack(spacing: 8) {
                        TextField("输入应用名称或 Bundle ID", text: $newExcludedApp)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addCustomExcludedApp() }
                        Button("添加") { addCustomExcludedApp() }
                            .disabled(newExcludedApp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !store.excludedApps.isEmpty {
                        FlowTags(items: store.excludedApps) { app in
                            store.removeExcludedApp(app)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Section(L10n.text("剪贴板自动规则与图片优化", en: "Auto-Rules & Image Protection")) {
                Toggle(isOn: $store.cleanURLTrackingParams) {
                    Label(L10n.text("URL 跟踪参数自动净化", en: "Strip URL Tracking Parameters"), systemImage: "link.badge.plus")
                    Text(L10n.text("自动移除 utm_*、spm、fbclid、gclid、igsh 等跟踪参数。", en: "Automatically removes utm_*, fbclid, gclid, spm and similar trackers."))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField(L10n.text("附加要移除的 URL 参数名（如 share_id）", en: "Extra URL query param to strip (e.g. share_id)"), text: $newTrackingParam)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addCustomTrackingParam() }
                        Button(L10n.text("添加", en: "Add")) { addCustomTrackingParam() }
                            .disabled(newTrackingParam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !store.customTrackingParams.isEmpty {
                        FlowTags(items: store.customTrackingParams) { key in
                            store.removeCustomTrackingParam(key)
                        }
                    }
                }
                .padding(.vertical, 2)

                Toggle(isOn: $store.trimTrailingWhitespace) {
                    Label(L10n.text("自动清理多行文本行尾空白", en: "Trim Trailing Line Whitespace"), systemImage: "text.alignleft")
                    Text(L10n.text("复制终端输出或代码时自动去除每行末尾多余空格。", en: "Strips trailing spaces/tabs on each line of copied text."))
                }

                Picker(L10n.text("截图最大边长限制", en: "Max Screenshot Dimension"), selection: $store.maxImageDimension) {
                    Text(L10n.text("原始分辨率（不缩放）", en: "Original (No Resize)")).tag(0)
                    Text("2560 px").tag(2560)
                    Text("1920 px").tag(1920)
                    Text("1440 px").tag(1440)
                }

                Toggle(isOn: $store.compressLargeImages) {
                    Label(L10n.text("超大截图自动压缩（> 1.5 MB）", en: "Compress Large Screenshots (> 1.5 MB)"), systemImage: "photo.badge.arrow.down")
                    Text(L10n.text("将超大 PNG 自动转为高画质 JPEG，大幅降低磁盘占用。", en: "Converts oversized PNGs to high-quality JPEG to save disk space."))
                }
            }

            Section(L10n.text("本机历史与存储", en: "History & Local Storage")) {
                Picker("历史上限（收藏不计入淘汰）", selection: $store.maxEntries) {
                    Text("200 条").tag(200)
                    Text("500 条").tag(500)
                    Text("1000 条").tag(1000)
                    Text("2000 条").tag(2000)
                    Text("5000 条").tag(5000)
                    Text("10000 条").tag(10000)
                }

                Picker("自动清理非收藏记录", selection: $store.retentionDays) {
                    Text("永不过期").tag(0)
                    Text("7 天后自动清理").tag(7)
                    Text("30 天后自动清理").tag(30)
                    Text("90 天后自动清理").tag(90)
                }

                LabeledContent("共 \(store.entries.count) 条", value: "\(favorites) 条收藏")

                HStack {
                    let counts = store.countsByKind()
                    ForEach(ClipboardEntryKind.allCases) { kind in
                        Label("\(kind.title) \(counts[kind, default: 0])", systemImage: kind.icon)
                            .font(.callout).foregroundStyle(.secondary)
                        if kind != ClipboardEntryKind.allCases.last { Spacer() }
                    }
                }

                LabeledContent {
                    HStack(spacing: 10) {
                        Text(ByteCountFormatter.string(fromByteCount: diskUsage, countStyle: .file))
                            .foregroundStyle(.secondary)
                        if let openInsights {
                            Button(L10n.text("存储洞察与瘦身…", en: "Storage Insights…"), action: openInsights)
                        }
                        Button(L10n.text("在访达中显示", en: "Show in Finder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([store.storage.baseDirectory])
                        }
                    }
                } label: {
                    Text(L10n.text("本地存储占用", en: "Local Disk Usage"))
                }

                HStack(spacing: 10) {
                    Menu("导出备份…") {
                        Button("仅导出收藏与短语（JSON）") { exportBackup(favoritesOnly: true) }
                        Button("导出全部历史元数据（JSON）") { exportBackup(favoritesOnly: false) }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Button("导入备份…") { importBackup() }
                    Spacer()
                    if let backupMessage {
                        Text(backupMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Button("清理非收藏记录…", role: .destructive) { confirmClear = true }
                    .disabled(favorites == store.entries.count)
            }

            Section("短语与收藏同步（iCloud Drive / 文件夹）") {
                Toggle(isOn: $store.enableSnippetSync) {
                    Label("自动同步收藏与常用短语", systemImage: "icloud.and.arrow.up")
                    Text("通过透明 JSON 文件在多台 Mac 间同步纯文本/链接/色值收藏，不经过第三方服务器。")
                }
                LabeledContent("同步目录") {
                    HStack(spacing: 8) {
                        Text(store.snippetSyncDirectoryURL.lastPathComponent)
                            .foregroundStyle(.secondary)
                            .help(store.snippetSyncDirectoryPath)
                        Button("设为 iCloud 素序目录") { useICloudSuiteSyncDirectory() }
                        Button("选择文件夹…") { chooseSyncDirectory() }
                    }
                }
                HStack {
                    if let status = store.snippetSyncStatus {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    } else if let last = store.lastSnippetSyncAt {
                        Text("上次同步：\(last.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("立即同步") { store.syncSnippetsNow() }
                }
            }

            Section(L10n.text("常用信息卡自动展开（默认关闭）", en: "Info Card Auto-Expand (Off by Default)")) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("新手信息卡模板", en: "Starter Info Cards"))
                        Text(L10n.text("一键导入地址、发票抬头、落款、今日日期 4 张常用信息卡示例，随时可编辑。", en: "Seeds 4 sample info cards (address, invoice, sign-off, today's date)."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.text("导入示例卡", en: "Import Samples")) {
                        let count = store.seedStarterInfoCards()
                        backupMessage = count > 0
                            ? L10n.text("已导入 \(count) 张常用信息卡", en: "Imported \(count) starter cards")
                            : L10n.text("示例信息卡已存在", en: "Starter cards already imported")
                    }
                }
                Toggle(isOn: $store.enableSnippetExpansion) {
                    Label(L10n.text("输入触发词自动填入常用信息卡", en: "Auto-Expand Info Cards Inline"), systemImage: "text.badge.checkmark")
                    Text(L10n.text("需开启辅助功能权限。在任意应用输入「\(store.snippetTriggerPrefix)别名」后按空格或 Tab 自动替换（适合常用地址、发票抬头与高频回复）。", en: "Requires Accessibility. Type '\(store.snippetTriggerPrefix)alias' + Space/Tab in any app to expand inline."))
                }
                if store.enableSnippetExpansion {
                    Picker(L10n.text("触发前缀", en: "Trigger Prefix"), selection: $store.snippetTriggerPrefix) {
                        Text("; （例如 ;email）").tag(";")
                        Text(": （例如 :email）").tag(":")
                        Text("/ （例如 /email）").tag("/")
                        Text("!! （例如 !!email）").tag("!!")
                    }
                }
            }

            if store.expertMode {
                Section(L10n.text("自定义 Shell 转换脚本管道", en: "Custom Shell Transform Scripts")) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.text("将选中文本通过 stdin 传入 zsh 命令并取 stdout 结果。", en: "Pipes selected text via stdin to /bin/zsh and captures stdout."))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField(L10n.text("脚本名称（如 jq 格式化）", en: "Name (e.g. jq pretty)"), text: $newScriptName)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 140)
                            TextField(L10n.text("命令（如 jq .）", en: "Command (e.g. jq .)"), text: $newScriptCommand)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addCustomScriptItem() }
                            Button(L10n.text("添加", en: "Add")) { addCustomScriptItem() }
                                .disabled(newScriptName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || newScriptCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        ForEach(store.customScripts) { script in
                            HStack(spacing: 8) {
                                Image(systemName: "terminal").foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(script.name).font(.system(size: 12.5, weight: .medium))
                                    Text(script.command).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    store.removeCustomScript(script.id)
                                } label: {
                                    Image(systemName: "trash").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section(L10n.text("本地 AI 快捷处理（可选 · 默认关闭）", en: "Optional AI Transforms (Off by Default)")) {
                    Toggle(isOn: $store.aiConfig.enabled) {
                        Label(L10n.text("启用 AI 快捷转换（翻译 / 摘要 / 解释代码 / 润色）", en: "Enable AI Transforms"), systemImage: "sparkles")
                        Text(L10n.text("纯原生 HTTP 请求，默认指向本机 Ollama，不上传任何历史记录。", en: "Direct URLSession HTTP call to local Ollama or any OpenAI-compatible API."))
                    }
                    if store.aiConfig.enabled {
                        HStack(spacing: 8) {
                            Text(L10n.text("快速预设：", en: "Preset:")).font(.caption).foregroundStyle(.secondary)
                            Button("Ollama (Local)") {
                                store.aiConfig.endpoint = "http://localhost:11434/v1/chat/completions"
                                store.aiConfig.model = "qwen2.5:7b"
                                store.aiConfig.apiKey = ""
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("OpenAI API") {
                                store.aiConfig.endpoint = "https://api.openai.com/v1/chat/completions"
                                store.aiConfig.model = "gpt-4o-mini"
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        TextField(L10n.text("API 地址", en: "Endpoint URL"), text: $store.aiConfig.endpoint)
                        TextField(L10n.text("模型名称", en: "Model"), text: $store.aiConfig.model)
                        SecureField(L10n.text("API Key（本地 Ollama 可留空）", en: "API Key (optional for local Ollama)"), text: $store.aiConfig.apiKey)
                    }
                }
            }

            Section(L10n.text("素序 · SuSuite 生态协同", en: "SuSuite Continuity")) {
                LocalSuiteStripView(currentScheme: "clipstack")
                Toggle(isOn: $store.syncSuiteAppearance) {
                    Text(L10n.text("同步素序外观模式", en: "Sync SuSuite Appearance"))
                    Text(L10n.text("在任意素序应用中切换浅色 / 深色 / 跟随系统时自动保持一致。", en: "Keeps Light, Dark, and System appearance synced across all SuSuite apps."))
                }
                Toggle(isOn: $store.autoPauseOnMeeting) {
                    Text(L10n.text("会议期间自动隐身", en: "Auto-Incognito During Meetings"))
                    Text(L10n.text("CalendarTodo 会前提醒触发时暂停监听，避免共享屏幕暴露剪贴板。", en: "Pauses monitoring on CalendarTodo meeting alerts to protect screen sharing."))
                }
                Toggle(isOn: $store.autoPauseOnFocus) {
                    Text(L10n.text("专注期间自动静默", en: "Auto-Mute During Focus"))
                    Text(L10n.text("CalendarTodo 开启番茄钟时暂停监听，专注结束自动恢复。", en: "Pauses monitoring when CalendarTodo starts a Pomodoro and resumes on finish."))
                }
                HStack(spacing: 8) {
                    Text(L10n.text("一键场景套餐：", en: "Scene Preset:")).font(.caption).foregroundStyle(.secondary)
                    Button(L10n.text("写作者套餐", en: "Writer")) {
                        store.autoPauseOnMeeting = true
                        store.autoPauseOnFocus = false
                        LocalSuiteBridge.postScenePreset("writer")
                    }
                    .controlSize(.small)
                    Button(L10n.text("上班族套餐", en: "Office")) {
                        store.autoPauseOnMeeting = true
                        store.autoPauseOnFocus = true
                        LocalSuiteBridge.postScenePreset("office")
                    }
                    .controlSize(.small)
                    Button(L10n.text("安静单品", en: "Quiet")) {
                        store.autoPauseOnMeeting = false
                        store.autoPauseOnFocus = false
                        LocalSuiteBridge.postScenePreset("quiet")
                    }
                    .controlSize(.small)
                }
                DisclosureGroup(L10n.text("自动化与 URL Scheme", en: "Automation & URL Schemes")) {
                    LabeledContent(L10n.text("打开 / 搜索", en: "Open / Search"), value: "clipstack://search?q=关键词")
                    LabeledContent(L10n.text("收藏短语", en: "Save Snippet"), value: "clipstack://save-snippet?text=正文&group=分组")
                    LabeledContent(L10n.text("粘贴栈下一条", en: "Paste Stack Next"), value: "clipstack://paste-next")
                    LabeledContent(L10n.text("隐身 / 恢复", en: "Pause / Resume"), value: "clipstack://pause?minutes=5 · clipstack://resume")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(L10n.text("关于与更新", en: "About & Updates")) {
                LabeledContent(L10n.text("当前版本", en: "Current Version"), value: "v\(UpdateChecker.currentAppVersion)")
                if let openOnboarding {
                    LabeledContent(L10n.text("首次使用引导", en: "Onboarding Guide")) {
                        Button(L10n.text("重新查看引导…", en: "Open Onboarding…"), action: openOnboarding)
                    }
                }
                HStack {
                    updateStatusView
                    Spacer()
                    if case .updateAvailable(let info) = updateResult {
                        Button(L10n.text("前往下载 v\(info.version)", en: "Download v\(info.version)")) {
                            NSWorkspace.shared.open(info.htmlURL)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button(checkingUpdate ? L10n.text("检查中…", en: "Checking…") : L10n.text("检查更新", en: "Check for Updates")) {
                        checkForUpdates()
                    }
                    .disabled(checkingUpdate)
                }
            }
        }
        .formStyle(.grouped)
        .tint(Color(red: 0.114, green: 0.435, blue: 0.886))
        .onAppear {
            isVisible = true
            refreshStatus()
        }
        .onDisappear {
            isVisible = false
        }
        .task(id: trusted) {
            guard !trusted else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { break }
                let nowTrusted = store.canPaste
                if nowTrusted != trusted {
                    trusted = nowTrusted
                    break
                }
            }
        }
        .onChange(of: store.entriesRevision) {
            guard isVisible else { return }
            refreshDiskUsageAsync()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard isVisible else { return }
            refreshStatus()
        }
        .alert("清理 \(store.entries.count - favorites) 条记录？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) {
                store.clearNonFavorites()
                refreshDiskUsageAsync()
            }
        } message: {
            Text("所有收藏都会保留。清理后无法撤销。")
        }
    }

    private func refreshStatus() {
        trusted = store.canPaste
        launchAtLogin = SMAppService.mainApp.status == .enabled
        refreshDiskUsageAsync()
    }

    private func refreshDiskUsageAsync() {
        let storage = store.storage
        Task.detached(priority: .utility) {
            let bytes = storage.totalDiskUsageBytes()
            await MainActor.run {
                diskUsage = bytes
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        launchError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchError = "设置失败：请确保应用位于「应用程序」文件夹中。"
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updateResult {
        case .none:
            Text("从 GitHub Releases 检查最新版本").font(.caption).foregroundStyle(.secondary)
        case .upToDate(let current):
            Label("已是最新版本（v\(current)）", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(.green)
        case .updateAvailable(let info):
            Label("发现新版本 v\(info.version)", systemImage: "arrow.down.circle.fill")
                .font(.caption).foregroundStyle(.blue)
        case .failed(let message):
            Text("检查失败：\(message)").font(.caption).foregroundStyle(.orange)
        }
    }

    private func checkForUpdates() {
        checkingUpdate = true
        Task {
            let result = await UpdateChecker.checkForUpdates()
            checkingUpdate = false
            updateResult = result
        }
    }

    private func exportBackup(favoritesOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = favoritesOnly ? "ClipStack-Snippets.json" : "ClipStack-Backup.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try store.exportEntriesJSON(favoritesOnly: favoritesOnly)
            try data.write(to: url, options: [.atomic])
            backupMessage = "已导出备份"
        } catch {
            backupMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let count = try store.importEntriesJSON(data)
            backupMessage = "已导入 \(count) 条新记录"
            diskUsage = store.diskUsageBytes()
        } catch {
            backupMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    private func useICloudSuiteSyncDirectory() {
        let icloudRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: icloudRoot.path) else {
            backupMessage = L10n.text("本机未启用 iCloud 云盘，可点右侧选择任意云同步文件夹。", en: "iCloud Drive is not enabled on this Mac.")
            return
        }
        let target = icloudRoot.appendingPathComponent("SuSuite/ClipStack-Cards", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            store.snippetSyncDirectoryPath = target.path
            store.enableSnippetSync = true
            store.syncSnippetsNow()
            backupMessage = L10n.text("已指向 iCloud 云盘 / SuSuite / ClipStack-Cards 并完成同步", en: "Synced to iCloud Drive / SuSuite / ClipStack-Cards")
        } catch {
            backupMessage = L10n.text("创建目录失败：\(error.localizedDescription)", en: "Failed: \(error.localizedDescription)")
        }
    }

    private func chooseSyncDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = store.snippetSyncDirectoryURL
        panel.prompt = "选择同步目录"
        if panel.runModal() == .OK, let url = panel.url {
            store.snippetSyncDirectoryPath = url.path
            if store.enableSnippetSync {
                store.syncSnippetsNow()
            }
        }
    }

    private func addCustomScriptItem() {
        store.addCustomScript(name: newScriptName, command: newScriptCommand)
        newScriptName = ""
        newScriptCommand = ""
    }

    private func addCustomSecretRegex() {
        secretPatternError = nil
        if store.addCustomSecretPattern(newSecretPattern) {
            newSecretPattern = ""
        } else {
            secretPatternError = L10n.text("正则表达式语法无效，请检查后重试。", en: "Invalid regular expression syntax.")
        }
    }

    private func addCustomTrackingParam() {
        store.addCustomTrackingParam(newTrackingParam)
        newTrackingParam = ""
    }

    private func addCustomExcludedApp() {
        store.addExcludedApp(newExcludedApp)
        newExcludedApp = ""
    }

    private func runningRegularApps() -> [String] {
        let excluded = Set(store.excludedApps.map { $0.lowercased() })
        return Array(Set(
            NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
                .compactMap(\.localizedName)
                .filter { !excluded.contains($0.lowercased()) }
        )).sorted()
    }
}

private struct FlowTags: View {
    let items: [String]
    let onRemove: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 6)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                HStack(spacing: 4) {
                    Text(item)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        onRemove(item)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}

private struct ShortcutRecorderButton: View {
    @Binding var shortcut: HotKeyShortcut
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if recording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(recording ? "请按下组合键…" : shortcut.displayString)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(recording ? .white : .primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    recording ? Color.accentColor : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 6)
                )
        }
        .buttonStyle(.plain)
        .onDisappear { stopRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            stopRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            stopRecording()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        recording = true
        let targetWindow = NSApp.keyWindow
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === targetWindow else { return event }
            if Int(event.keyCode) == kVK_Escape {
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            // Require at least one non-shift modifier so ordinary typing is never hijacked.
            guard !flags.intersection([.command, .option, .control]).isEmpty else {
                NSSound.beep()
                return nil
            }
            let carbonMods = HotKeyShortcut.carbonModifiers(from: flags)
            shortcut = HotKeyShortcut(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

private struct LocalSuiteStripView: View {
    let currentScheme: String

    private struct SuiteMember: Identifiable {
        let id: String
        let name: String
        let fallbackSymbol: String
        let mineralColor: Color
    }

    @State private var resolvedApps: [String: (url: URL, icon: NSImage)] = [:]

    private let members: [SuiteMember] = [
        .init(id: "suworkbench", name: "工作台", fallbackSymbol: "square.grid.2x2", mineralColor: Color(red: 0.169, green: 0.357, blue: 0.471)),
        .init(id: "clipstack", name: "ClipStack", fallbackSymbol: "doc.on.clipboard", mineralColor: Color(red: 0.114, green: 0.435, blue: 0.886)),
        .init(id: "calendartodo", name: "CalendarTodo", fallbackSymbol: "calendar", mineralColor: Color(red: 0.875, green: 0.420, blue: 0.153)),
        .init(id: "markwrite", name: "MarkWrite", fallbackSymbol: "doc.text", mineralColor: Color(red: 0.784, green: 0.235, blue: 0.180)),
        .init(id: "activitylogger", name: "素时账本", fallbackSymbol: "chart.bar.xaxis", mineralColor: Color(red: 0.118, green: 0.549, blue: 0.463))
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(members) { m in
                let isSelf = m.id == currentScheme
                let resolved = resolvedApps[m.id]
                let installed = isSelf || resolved != nil
                Button {
                    if let url = resolved?.url, !isSelf {
                        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                    } else if !installed, let portal = URL(string: "https://wanglinwuying.github.io/SuSuite/") {
                        NSWorkspace.shared.open(portal)
                    }
                } label: {
                    VStack(spacing: 5) {
                        if let icon = resolved?.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 26, height: 26)
                        } else {
                            Image(systemName: m.fallbackSymbol)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 26)
                        }
                        Text(m.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(installed ? .primary : .secondary)
                            .lineLimit(1)
                        HStack(spacing: 3) {
                            Circle()
                                .fill(installed ? m.mineralColor : Color.secondary.opacity(0.32))
                                .frame(width: 5.5, height: 5.5)
                            Text(isSelf ? L10n.text("本应用", en: "Current") : (installed ? L10n.text("已就绪", en: "Ready") : L10n.text("未安装", en: "Install")))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 4)
                    .background(
                        isSelf ? m.mineralColor.opacity(0.08) : Color.primary.opacity(0.03),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelf ? m.mineralColor.opacity(0.28) : Color.primary.opacity(0.07), lineWidth: isSelf ? 0.8 : 0.5)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
        .onAppear(perform: refreshResolvedApps)
    }

    private func refreshResolvedApps() {
        var next: [String: (url: URL, icon: NSImage)] = [:]
        for m in members {
            if let url = URL(string: "\(m.id)://").flatMap({ NSWorkspace.shared.urlForApplication(toOpen: $0) }) {
                next[m.id] = (url, NSWorkspace.shared.icon(forFile: url.path))
            }
        }
        resolvedApps = next
    }
}
