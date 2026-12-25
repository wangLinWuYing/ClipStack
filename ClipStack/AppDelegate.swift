import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ClipboardStore()
    private lazy var windows = ClipboardPanelController(store: store)
    private let hotKeyCenter = HotKeyCenter()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        registerHotKeys()
        configureMenuBar()
        observeStatusUpdates()
        store.startMonitoring()
        DispatchQueue.main.async { [weak self] in self?.showLibrary() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLibrary()
        return true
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
        button.toolTip = "ClipStack · 打开历史记录，右键显示菜单"
        button.target = self
        button.action = #selector(statusClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func observeStatusUpdates() {
        store.$isPaused
            .receive(on: RunLoop.main)
            .sink { [weak self] paused in
                guard let button = self?.statusItem.button else { return }
                button.appearsDisabled = paused
                button.toolTip = paused
                    ? "ClipStack（已暂停监听）· 右键恢复监听"
                    : "ClipStack · 打开历史记录，右键显示菜单"
            }
            .store(in: &cancellables)
    }

    @objc private func statusClick() {
        guard let event = NSApp.currentEvent,
              event.type == .rightMouseUp || event.modifierFlags.contains(.control) else {
            showLibrary()
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "打开 ClipStack", action: #selector(showLibrary), keyEquivalent: "")
        menu.addItem(.separator())

        if store.isPaused {
            menu.addItem(withTitle: "恢复剪贴板监听", action: #selector(resumeMonitoring), keyEquivalent: "")
        } else {
            let pauseMenu = NSMenu()
            pauseMenu.addItem(withTitle: "暂停 5 分钟", action: #selector(pause5Minutes), keyEquivalent: "")
            pauseMenu.addItem(withTitle: "暂停 15 分钟", action: #selector(pause15Minutes), keyEquivalent: "")
            pauseMenu.addItem(withTitle: "暂停直到手动恢复", action: #selector(pauseIndefinitely), keyEquivalent: "")
            pauseMenu.items.forEach { $0.target = self }
            let pauseItem = NSMenuItem(title: "隐身模式（暂停监听）", action: nil, keyEquivalent: "")
            pauseItem.submenu = pauseMenu
            menu.addItem(pauseItem)
        }

        menu.addItem(.separator())
        let stackTitle = store.isStackRecording ? "停止粘贴栈录制" : "开始粘贴栈录制"
        menu.addItem(withTitle: stackTitle, action: #selector(toggleStackRecording), keyEquivalent: "")
        if !store.pasteStack.isEmpty {
            menu.addItem(withTitle: "粘贴栈下一条（剩余 \(store.pasteStack.count) 条 · \(store.stackHotKeyShortcut.displayString)）", action: #selector(pasteNextFromStack), keyEquivalent: "")
            menu.addItem(withTitle: "清空粘贴栈", action: #selector(clearPasteStack), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 ClipStack", action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc func showLibrary() { windows.showLibrary() }
    @objc func showSettings() { windows.showSettings() }
    @objc private func resumeMonitoring() { store.resumeMonitoring() }
    @objc private func pause5Minutes() { store.pauseMonitoring(minutes: 5) }
    @objc private func pause15Minutes() { store.pauseMonitoring(minutes: 15) }
    @objc private func pauseIndefinitely() { store.pauseMonitoring(minutes: nil) }
    @objc private func toggleStackRecording() { store.toggleStackRecording() }
    @objc private func pasteNextFromStack() { windows.pasteNextFromStack() }
    @objc private func clearPasteStack() { store.clearPasteStack() }
    @objc private func quit() { NSApp.terminate(nil) }
}
