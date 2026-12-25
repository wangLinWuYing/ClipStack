import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = ClipboardStore()
    private lazy var windows = ClipboardPanelController(store: store)
    private var hotKeyCenter: HotKeyCenter?
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let center = HotKeyCenter(shortcut: store.hotKeyShortcut) { [weak self] in
            self?.windows.toggleQuick()
        }
        hotKeyCenter = center
        store.hotKeyRegistered = center.register()
        store.onHotKeyChange = { [weak center] shortcut in
            center?.register(shortcut: shortcut) == true
        }
        configureMenuBar()
        store.startMonitoring()
        DispatchQueue.main.async { [weak self] in self?.showLibrary() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLibrary()
        return true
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

    @objc private func statusClick() {
        guard let event = NSApp.currentEvent,
              event.type == .rightMouseUp || event.modifierFlags.contains(.control) else {
            showLibrary()
            return
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "打开 ClipStack", action: #selector(showLibrary), keyEquivalent: "")
        menu.addItem(.separator())
        let stackTitle = store.isStackRecording ? "停止粘贴栈录制" : "开始粘贴栈录制"
        menu.addItem(withTitle: stackTitle, action: #selector(toggleStackRecording), keyEquivalent: "")
        if !store.pasteStack.isEmpty {
            menu.addItem(withTitle: "粘贴栈下一条（剩余 \(store.pasteStack.count) 条）", action: #selector(pasteNextFromStack), keyEquivalent: "")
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
    @objc private func toggleStackRecording() { store.toggleStackRecording() }
    @objc private func pasteNextFromStack() { windows.pasteNextFromStack() }
    @objc private func clearPasteStack() { store.clearPasteStack() }
    @objc private func quit() { NSApp.terminate(nil) }
}
