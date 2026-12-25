import AppKit
import SwiftUI

@MainActor
final class ClipboardPanelController: NSObject {
    private let store: ClipboardStore
    private lazy var library = makeLibrary()
    private lazy var settings = makeSettings()
    private var quick: QuickPanel?
    private var previousApp: NSRunningApplication?

    init(store: ClipboardStore) {
        self.store = store
        super.init()
        rememberFrontmostApp()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(rememberFrontmostApp),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
    }

    @objc private func rememberFrontmostApp() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              app.activationPolicy == .regular else { return }
        previousApp = app
    }

    func showLibrary() {
        dismissQuick()
        rememberFrontmostApp()
        present(library)
        library.makeFirstResponder(nil)
    }

    func showSettings() {
        dismissQuick()
        present(settings)
    }

    private func present(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func toggleQuick() {
        if quick != nil {
            dismissQuick()
            return
        }
        rememberFrontmostApp()
        store.pollPasteboard()
        let panel = QuickPanel(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 424),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.title = "ClipStack 快速粘贴"
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: browser(quick: true))
        panel.onResign = { [weak self, weak panel] in
            guard let self, panel === self.quick else { return }
            self.dismissQuick()
        }
        quick = panel
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            let width = min(frame.width - 24, 660)
            let height = min(frame.height - 24, 424)
            panel.setFrame(NSRect(x: frame.midX - width / 2, y: frame.midY - height / 2,
                                  width: width, height: height).integral, display: false)
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }

    private func dismissQuick() {
        let panel = quick
        quick = nil
        panel?.orderOut(nil)
    }

    func pasteNextFromStack() {
        let destination = previousApp
        dismissQuick()
        store.pasteNextFromStack(into: destination)
    }

    func pasteNextFromStackGlobally() {
        rememberFrontmostApp()
        let destination = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? previousApp
            : NSWorkspace.shared.frontmostApplication
        dismissQuick()
        store.pasteNextFromStack(into: destination)
    }

    private func browser(quick: Bool) -> ClipboardPanelView {
        ClipboardPanelView(store: store, quick: quick, close: { [weak self] in
            if quick { self?.dismissQuick() } else { self?.library.close() }
        }, openLibrary: { [weak self] in
            self?.showLibrary()
        }, openQuick: { [weak self] in
            self?.toggleQuick()
        }, openSettings: { [weak self] in
            self?.showSettings()
        }, paste: { [weak self] entry, plainText in
            guard let self else { return }
            let destination = self.previousApp
            if quick { self.dismissQuick() } else { self.library.orderOut(nil) }
            self.store.paste(entry, into: destination, plainText: plainText)
        }, pasteRaw: { [weak self] text in
            guard let self else { return }
            let destination = self.previousApp
            if quick { self.dismissQuick() } else { self.library.orderOut(nil) }
            self.store.pasteRawString(text, into: destination)
        }, pasteNextStack: { [weak self] in
            guard let self else { return }
            let destination = self.previousApp
            if quick { self.dismissQuick() } else { self.library.orderOut(nil) }
            self.store.pasteNextFromStack(into: destination)
        })
    }

    private func makeLibrary() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 610),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "ClipStack"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: browser(quick: false))
        window.contentMinSize = NSSize(width: 760, height: 460)
        window.center()
        window.setFrameAutosaveName("ClipStackLibrary")
        return window
    }

    private func makeSettings() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "ClipStack 设置"
        window.contentMinSize = NSSize(width: 480, height: 520)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ClipStackSettings(store: store))
        window.center()
        return window
    }
}

private final class QuickPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onResign: (() -> Void)?

    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}
