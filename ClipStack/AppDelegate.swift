import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ClipboardStore()
    private lazy var windows = ClipboardPanelController(store: store)
    private lazy var snippetExpander = SnippetExpander(store: store)
    private let hotKeyCenter = HotKeyCenter()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var cancellables: Set<AnyCancellable> = []
    private var suiteObservers: [NSObjectProtocol] = []
    private var pausedByFocus = false
    private var didFinishLaunching = false
    private var pendingCommands: [URLCommand] = []
    private var launchedViaURL = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }
        NSApp.setActivationPolicy(.accessory)
        store.themeMode.apply()
        registerHotKeys()
        configureMenuBar()
        observeStatusUpdates()
        observeSuiteEvents()
        if store.activeSuiteProjectName == nil, let hydrated = LocalSuiteBridge.readWorkbenchActiveProject() {
            store.activeSuiteProjectName = hydrated
        }
        snippetExpander.updateEnabled(store.enableSnippetExpansion)
        store.startMonitoring()
        didFinishLaunching = true
        if !pendingCommands.isEmpty {
            let queued = pendingCommands
            pendingCommands.removeAll()
            for cmd in queued {
                handle(cmd)
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.launchedViaURL else { return }
            if !self.store.onboardingCompleted {
                self.windows.showOnboarding()
            } else {
                self.showLibrary()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        for observer in suiteObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        suiteObservers.removeAll()
        snippetExpander.updateEnabled(false)
        store.stopMonitoring()
        store.storage.close()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLibrary()
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let command = URLCommand.parse(url) else { continue }
            launchedViaURL = true
            if didFinishLaunching {
                handle(command)
            } else {
                pendingCommands.append(command)
            }
        }
    }

    private func handle(_ command: URLCommand) {
        switch command {
        case .openLibrary:
            showLibrary()
        case .toggleQuick:
            windows.toggleQuick()
        case .search(let query):
            store.pendingSearchQuery = query
            showLibrary()
        case .copyEntry(let id):
            if let entry = store.entries.first(where: { $0.id == id }), !entry.isLocked {
                store.copy(entry)
                HUDPanelController.shared.show(
                    icon: "doc.on.doc.fill",
                    title: L10n.text("已复制记录", en: "Copied to Clipboard"),
                    subtitle: entry.preview,
                    tint: .indigo
                )
            }
        case .pasteNextStack:
            windows.pasteNextFromStackGlobally()
        case .pause(let minutes):
            store.pauseMonitoring(minutes: minutes)
            let title = minutes.map { L10n.text("隐身模式：已暂停 \($0) 分钟", en: "Incognito: Paused for \($0)m") }
                ?? L10n.text("隐身模式：已暂停监听", en: "Incognito: Monitoring Paused")
            HUDPanelController.shared.show(icon: "eye.slash.fill", title: title, tint: .orange)
        case .resume:
            resumeMonitoring()
        case .saveSnippet(let text, let alias, let group):
            if let saved = store.saveExternalSnippet(text: text, alias: alias, group: group) {
                HUDPanelController.shared.show(
                    icon: "star.fill",
                    title: L10n.text("已收藏为 ClipStack 短语", en: "Saved as ClipStack Snippet"),
                    subtitle: saved.preview,
                    tint: .indigo
                )
            }
        case .openSettings:
            showSettings()
        case .openInsights:
            showInsights()
        }
    }

    private func registerHotKeys() {
        store.hotKeyRegistered = hotKeyCenter.register(slot: .quickPanel, shortcut: store.hotKeyShortcut) { [weak self] in
            self?.windows.toggleQuick()
        }
        store.stackHotKeyRegistered = hotKeyCenter.register(slot: .pasteStackNext, shortcut: store.stackHotKeyShortcut) { [weak self] in
            self?.windows.pasteNextFromStackGlobally()
        }
        store.onHotKeyChange = { [weak self] shortcut in
            guard let self else { return false }
            return self.hotKeyCenter.register(slot: .quickPanel, shortcut: shortcut) { [weak self] in
                self?.windows.toggleQuick()
            }
        }
        store.onStackHotKeyChange = { [weak self] shortcut in
            guard let self else { return false }
            return self.hotKeyCenter.register(slot: .pasteStackNext, shortcut: shortcut) { [weak self] in
                self?.windows.pasteNextFromStackGlobally()
            }
        }
    }

    private func configureMenuBar() {
        guard let button = statusItem.button else { return }
        let icon = NSApp.applicationIconImage.copy() as? NSImage
        icon?.size = NSSize(width: 18, height: 18)
        button.image = icon
        button.imageScaling = .scaleProportionallyDown
        button.toolTip = L10n.text("ClipStack · 打开历史记录，右键显示菜单", en: "ClipStack · Click to open history, right-click for menu")
        button.target = self
        button.action = #selector(statusClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func observeStatusUpdates() {
        store.$isPaused
            .receive(on: RunLoop.main)
            .sink { [weak self] paused in
                guard let self else { return }
                if !paused { self.pausedByFocus = false }
                guard let button = self.statusItem.button else { return }
                button.appearsDisabled = paused
                button.toolTip = paused
                    ? L10n.text("ClipStack（已暂停监听）· 右键恢复监听", en: "ClipStack (Paused) · Right-click to resume")
                    : L10n.text("ClipStack · 打开历史记录，右键显示菜单", en: "ClipStack · Click to open history, right-click for menu")
            }
            .store(in: &cancellables)

        store.$enableSnippetExpansion
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                self?.snippetExpander.updateEnabled(enabled)
            }
            .store(in: &cancellables)
    }

    private func observeSuiteEvents() {
        let obs = DistributedNotificationCenter.default().addObserver(
            forName: LocalSuiteBridge.meetingStartingNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let rawDuration = (note.userInfo?["durationMinutes"] as? Int) ?? 45
            let title = (note.userInfo?["title"] as? String) ?? ""
            Task { @MainActor [weak self] in
                guard let self, self.store.autoPauseOnMeeting, !self.store.isPaused else { return }
                let pauseMinutes = max(15, min(120, rawDuration))
                self.store.pauseMonitoring(minutes: pauseMinutes)
                HUDPanelController.shared.show(
                    icon: "eye.slash.fill",
                    title: L10n.text("会议即将开始：已自动隐身 \(pauseMinutes) 分钟", en: "Meeting Starting: Incognito for \(pauseMinutes)m"),
                    subtitle: title.isEmpty ? nil : title,
                    tint: .orange
                )
            }
        }
        suiteObservers.append(obs)

        let focusStartObs = DistributedNotificationCenter.default().addObserver(
            forName: LocalSuiteBridge.focusStartedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let rawMinutes = (note.userInfo?["minutes"] as? Int) ?? 25
            let project = (note.userInfo?["project"] as? String) ?? ""
            Task { @MainActor [weak self] in
                guard let self, self.store.autoPauseOnFocus, !self.store.isPaused else { return }
                let pauseMinutes = max(5, min(180, rawMinutes))
                self.pausedByFocus = true
                self.store.pauseMonitoring(minutes: pauseMinutes)
                HUDPanelController.shared.show(
                    icon: "moon.zzz.fill",
                    title: L10n.text("进入专注：已静默监听 \(pauseMinutes) 分钟", en: "Focus Started: Muted for \(pauseMinutes)m"),
                    subtitle: project.isEmpty ? nil : project,
                    tint: Color(red: 0.875, green: 0.420, blue: 0.153)
                )
            }
        }
        suiteObservers.append(focusStartObs)

        let focusEndObs = DistributedNotificationCenter.default().addObserver(
            forName: LocalSuiteBridge.focusEndedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.pausedByFocus else { return }
                self.pausedByFocus = false
                if self.store.isPaused {
                    self.store.resumeMonitoring()
                }
            }
        }
        suiteObservers.append(focusEndObs)

        let themeObs = DistributedNotificationCenter.default().addObserver(
            forName: LocalSuiteBridge.appearanceChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let source = note.userInfo?["source"] as? String
            let rawMode = note.userInfo?["mode"] as? String
            Task { @MainActor [weak self] in
                guard let self, source != "ClipStack", let rawMode else { return }
                self.store.applyRemoteThemeMode(rawMode)
            }
        }
        suiteObservers.append(themeObs)

        let presetObs = DistributedNotificationCenter.default().addObserver(
            forName: LocalSuiteBridge.presetAppliedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let mode = (note.userInfo?["mode"] as? String)?.lowercased()
            Task { @MainActor [weak self] in
                guard let self, let mode else { return }
                switch mode {
                case "writer":
                    self.store.autoPauseOnMeeting = true
                    self.store.autoPauseOnFocus = false
                case "office":
                    self.store.autoPauseOnMeeting = true
                    self.store.autoPauseOnFocus = true
                case "quiet":
                    self.store.autoPauseOnMeeting = false
                    self.store.autoPauseOnFocus = false
                default:
                    break
                }
            }
        }
        suiteObservers.append(presetObs)

        let projectObs = DistributedNotificationCenter.default().addObserver(
            forName: LocalSuiteBridge.projectActivatedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let name = LocalSuiteBridge.projectName(fromActivatedUserInfo: note.userInfo) else { return }
            Task { @MainActor [weak self] in
                self?.store.activeSuiteProjectName = name
            }
        }
        suiteObservers.append(projectObs)
    }

    @objc private func statusClick() {
        guard let event = NSApp.currentEvent,
              event.type == .rightMouseUp || event.modifierFlags.contains(.control) else {
            showLibrary()
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: L10n.text("打开 ClipStack", en: "Open ClipStack"), action: #selector(showLibrary), keyEquivalent: "")
        menu.addItem(.separator())

        if store.isPaused {
            menu.addItem(withTitle: L10n.text("恢复剪贴板监听", en: "Resume Monitoring"), action: #selector(resumeMonitoring), keyEquivalent: "")
        } else {
            let pauseMenu = NSMenu()
            pauseMenu.addItem(withTitle: L10n.text("暂停 5 分钟", en: "Pause for 5 Minutes"), action: #selector(pause5Minutes), keyEquivalent: "")
            pauseMenu.addItem(withTitle: L10n.text("暂停 15 分钟", en: "Pause for 15 Minutes"), action: #selector(pause15Minutes), keyEquivalent: "")
            pauseMenu.addItem(withTitle: L10n.text("暂停直到手动恢复", en: "Pause Until Resumed"), action: #selector(pauseIndefinitely), keyEquivalent: "")
            pauseMenu.items.forEach { $0.target = self }
            let pauseItem = NSMenuItem(title: L10n.text("隐身模式（暂停监听）", en: "Incognito Mode (Pause)"), action: nil, keyEquivalent: "")
            pauseItem.submenu = pauseMenu
            menu.addItem(pauseItem)
        }

        menu.addItem(.separator())
        let stackTitle = store.isStackRecording
            ? L10n.text("停止粘贴栈录制", en: "Stop Paste Stack Recording")
            : L10n.text("开始粘贴栈录制", en: "Start Paste Stack Recording")
        menu.addItem(withTitle: stackTitle, action: #selector(toggleStackRecording), keyEquivalent: "")
        if !store.pasteStack.isEmpty {
            menu.addItem(
                withTitle: L10n.text(
                    "粘贴栈下一条（剩余 \(store.pasteStack.count) 条 · \(store.stackHotKeyShortcut.displayString)）",
                    en: "Paste Next from Stack (\(store.pasteStack.count) left · \(store.stackHotKeyShortcut.displayString))"
                ),
                action: #selector(pasteNextFromStack),
                keyEquivalent: ""
            )
            menu.addItem(withTitle: L10n.text("清空粘贴栈", en: "Clear Paste Stack"), action: #selector(clearPasteStack), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text("存储与使用洞察…", en: "Storage Insights…"), action: #selector(showInsights), keyEquivalent: "")
        menu.addItem(withTitle: L10n.text("设置…", en: "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text("退出 ClipStack", en: "Quit ClipStack"), action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc func showLibrary() { windows.showLibrary() }
    @objc func showSettings() { windows.showSettings() }
    @objc func showInsights() { windows.showInsights() }
    @objc private func resumeMonitoring() {
        store.resumeMonitoring()
        HUDPanelController.shared.show(icon: "eye.fill", title: L10n.text("已恢复剪贴板监听", en: "Monitoring Resumed"), tint: .green)
    }
    @objc private func pause5Minutes() {
        store.pauseMonitoring(minutes: 5)
        HUDPanelController.shared.show(icon: "eye.slash.fill", title: L10n.text("隐身模式：已暂停 5 分钟", en: "Incognito: Paused for 5m"), tint: .orange)
    }
    @objc private func pause15Minutes() {
        store.pauseMonitoring(minutes: 15)
        HUDPanelController.shared.show(icon: "eye.slash.fill", title: L10n.text("隐身模式：已暂停 15 分钟", en: "Incognito: Paused for 15m"), tint: .orange)
    }
    @objc private func pauseIndefinitely() {
        store.pauseMonitoring(minutes: nil)
        HUDPanelController.shared.show(icon: "eye.slash.fill", title: L10n.text("隐身模式：已暂停监听", en: "Incognito: Monitoring Paused"), tint: .orange)
    }
    @objc private func toggleStackRecording() {
        store.toggleStackRecording()
        HUDPanelController.shared.show(
            icon: store.isStackRecording ? "square.stack.3d.up.fill" : "square.stack.3d.up",
            title: store.isStackRecording
                ? L10n.text("已开启粘贴栈录制", en: "Paste Stack Recording On")
                : L10n.text("已停止粘贴栈录制", en: "Paste Stack Recording Off"),
            tint: .indigo
        )
    }
    @objc private func pasteNextFromStack() { windows.pasteNextFromStack() }
    @objc private func clearPasteStack() { store.clearPasteStack() }
    @objc private func quit() { NSApp.terminate(nil) }
}
