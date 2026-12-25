import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct ClipStackSettings: View {
    @ObservedObject var store: ClipboardStore
    @State private var confirmClear = false
    @State private var trusted = false
    @State private var launchAtLogin = false
    @State private var launchError: String?
    @State private var newExcludedApp = ""
    @State private var diskUsage: Int64 = 0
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

                Toggle(isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                )) {
                    Label("开机自动启动", systemImage: "power")
                    if let launchError {
                        Text(launchError).foregroundStyle(.orange)
                    } else {
                        Text("登录 macOS 时自动在菜单栏启动 ClipStack。")
                    }
                }

                Toggle(isOn: $store.enableImageOCR) {
                    Label("自动识别截图文字（离线 OCR）", systemImage: "text.viewfinder")
                    Text("使用系统 Vision 框架本地提取图片文字，支持直接搜索截图内容。")
                }
            }

            Section("自动粘贴") {
                LabeledContent {
                    if trusted {
                        Label("已开启", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("请求权限…") { store.requestAccessibilityPermission() }
                    }
                } label: {
                    Label("辅助功能权限", systemImage: "accessibility")
                    Text("未授权时仍可复制，返回原应用后按 ⌘V 粘贴。")
                }
            }

            Section("键盘快捷键") {
                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutRecorderButton(shortcut: $store.hotKeyShortcut)
                        if store.hotKeyShortcut != .default {
                            Button("恢复默认") { store.resetHotKey() }
                                .buttonStyle(.link)
                                .font(.callout)
                        }
                    }
                } label: {
                    Text("显示或隐藏快速面板")
                    if !store.hotKeyRegistered {
                        Text("全局注册失败，请尝试其他组合键").foregroundStyle(.orange)
                    }
                }
                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutRecorderButton(shortcut: $store.stackHotKeyShortcut)
                        if store.stackHotKeyShortcut != .defaultPasteStack {
                            Button("恢复默认") { store.resetStackHotKey() }
                                .buttonStyle(.link)
                                .font(.callout)
                        }
                    }
                } label: {
                    Text("粘贴栈依次出栈（全局）")
                    if !store.stackHotKeyRegistered {
                        Text("全局注册失败，请尝试其他组合键").foregroundStyle(.orange)
                    }
                }
                LabeledContent("搜索", value: "⌘ F")
                LabeledContent("选择记录", value: "↑  ↓")
                LabeledContent("粘贴选中项", value: "↩")
                LabeledContent("纯文本粘贴选中项", value: "⇧ ↩")
                LabeledContent("快速粘贴（未编辑搜索框时）", value: "1 – 9")
                LabeledContent("快速预览图片/文件（历史窗口）", value: "Space")
                LabeledContent("关闭窗口", value: "Esc")
            }

            Section("隐私保护") {
                Toggle(isOn: $store.ignoreSensitivePasteboard) {
                    Label("忽略密码管理器与敏感内容", systemImage: "lock.shield")
                    Text("自动跳过标记为 Concealed / Transient 的剪贴板内容。")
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

            Section(L10n.text("本机历史与存储（SQLite + FTS5）", en: "History & Storage (SQLite + FTS5)")) {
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
                        Button("在访达中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([store.storage.baseDirectory])
                        }
                    }
                } label: {
                    Text("本地存储占用")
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

            Section(L10n.text("关于与更新", en: "About & Updates")) {
                LabeledContent("当前版本", value: "v\(UpdateChecker.currentAppVersion)")
                HStack {
                    updateStatusView
                    Spacer()
                    if case .updateAvailable(let info) = updateResult {
                        Button("前往下载 v\(info.version)") {
                            NSWorkspace.shared.open(info.htmlURL)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button(checkingUpdate ? "检查中…" : "检查更新") {
                        checkForUpdates()
                    }
                    .disabled(checkingUpdate)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshStatus() }
        .onChange(of: store.entries.count) { diskUsage = store.diskUsageBytes() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshStatus()
        }
        .alert("清理 \(store.entries.count - favorites) 条记录？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) {
                store.clearNonFavorites()
                diskUsage = store.diskUsageBytes()
            }
        } message: {
            Text("所有收藏都会保留。清理后无法撤销。")
        }
    }

    private func refreshStatus() {
        trusted = store.canPaste
        launchAtLogin = SMAppService.mainApp.status == .enabled
        diskUsage = store.diskUsageBytes()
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
    }

    private func startRecording() {
        stopRecording()
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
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
