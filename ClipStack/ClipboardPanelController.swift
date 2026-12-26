import AppKit
import SwiftUI

@MainActor
final class ClipboardPanelController: NSObject {
    private let store: ClipboardStore
    private lazy var library = makeLibrary()
    private lazy var settings = makeSettings()
    private lazy var insights = makeInsights()
    private var onboardingWindow: NSWindow?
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

    func showInsights() {
        dismissQuick()
        present(insights)
    }

    func showOnboarding() {
        dismissQuick()
        if let existing = onboardingWindow {
            present(existing)
            return
        }
        let window = EscDismissWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text("欢迎使用 ClipStack 2.0", en: "Welcome to ClipStack 2.0")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: OnboardingView(store: store, onFinish: { [weak self, weak window] in
            self?.store.onboardingCompleted = true
            window?.orderOut(nil)
            self?.showLibrary()
        }))
        window.center()
        onboardingWindow = window
        present(window)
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
        let quickHost = NSHostingView(rootView: browser(quick: true))
        quickHost.sizingOptions = []
        panel.contentView = quickHost
        panel.onResign = { [weak self, weak panel] in
            guard let self, panel === self.quick else { return }
            self.dismissQuick()
        }
        quick = panel
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let frame = screen.visibleFrame
            let width = min(frame.width - 24, 660)
            let height = min(frame.height - 24, 424)
            let rect = Self.quickPanelFrame(
                position: store.quickPanelPosition,
                mouseLocation: NSEvent.mouseLocation,
                visibleFrame: frame,
                size: NSSize(width: width, height: height)
            )
            panel.setFrame(rect, display: false)
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
    }

    private func dismissQuick() {
        let panel = quick
        quick = nil
        panel?.orderOut(nil)
    }

    static func quickPanelFrame(
        position: QuickPanelPosition,
        mouseLocation: NSPoint,
        visibleFrame: NSRect,
        size: NSSize
    ) -> NSRect {
        switch position {
        case .center:
            return NSRect(
                x: visibleFrame.midX - size.width / 2,
                y: visibleFrame.midY - size.height / 2,
                width: size.width,
                height: size.height
            ).integral
        case .nearMouse:
            let margin: CGFloat = 16
            let rawX = mouseLocation.x - size.width / 2
            let rawY = mouseLocation.y - size.height - 18
            let clampedX = min(max(visibleFrame.minX + margin, rawX), visibleFrame.maxX - size.width - margin)
            let clampedY = min(max(visibleFrame.minY + margin, rawY), visibleFrame.maxY - size.height - margin)
            return NSRect(x: clampedX, y: clampedY, width: size.width, height: size.height).integral
        }
    }

    func pasteNextFromStack() {
        let destination = previousApp
        dismissQuick()
        pasteStackWithHUD(into: destination)
    }

    func pasteNextFromStackGlobally() {
        rememberFrontmostApp()
        let destination = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? previousApp
            : NSWorkspace.shared.frontmostApplication
        dismissQuick()
        pasteStackWithHUD(into: destination)
    }

    private func pasteStackWithHUD(into destination: NSRunningApplication?) {
        guard let next = store.popNextFromStack() else {
            HUDPanelController.shared.show(
                icon: "square.stack.3d.up.slash",
                title: L10n.text("粘贴栈为空", en: "Paste Stack is Empty"),
                subtitle: L10n.text("开启录制或右键条目加入粘贴栈", en: "Enable recording or add items to stack"),
                tint: .secondary
            )
            return
        }
        store.paste(next, into: destination)
        store.playFeedbackSound(stackPop: true)
        let remaining = store.pasteStack.count
        let nextPreview = store.stackModeFIFO ? store.pasteStack.first?.preview : store.pasteStack.last?.preview
        let title = remaining > 0
            ? L10n.text("已粘贴 · 粘贴栈剩余 \(remaining) 条", en: "Pasted · \(remaining) left in Stack")
            : L10n.text("已粘贴最后一条 · 粘贴栈已清空", en: "Pasted Last Item · Stack Empty")
        let sub = nextPreview.map { L10n.text("下一条：\($0)", en: "Next: \($0)") }
        HUDPanelController.shared.show(icon: "square.stack.3d.up.fill", title: title, subtitle: sub, tint: .indigo)
    }

    private func resizeQuickPanel(expanded: Bool) {
        guard let panel = quick else { return }
        let targetWidth: CGFloat = expanded ? 940 : 660
        let screen = panel.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width = min(visible.width - 24, targetWidth)
        let current = panel.frame
        let rawX = current.midX - width / 2
        let clampedX = min(max(visible.minX + 12, rawX), visible.maxX - width - 12)
        let newFrame = NSRect(x: clampedX, y: current.origin.y, width: width, height: current.height).integral
        panel.setFrame(newFrame, display: true, animate: true)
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
        }, openInsights: { [weak self] in
            self?.showInsights()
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
        }, onQuickPreviewToggle: { [weak self] expanded in
            if quick { self?.resizeQuickPanel(expanded: expanded) }
        })
    }

    private func makeLibrary() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 610),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "ClipStack"
        window.isReleasedWhenClosed = false
        let libHost = NSHostingView(rootView: browser(quick: false))
        libHost.sizingOptions = []
        window.contentView = libHost
        window.contentMinSize = NSSize(width: 760, height: 460)
        window.center()
        window.setFrameAutosaveName("ClipStackLibrary")
        return window
    }

    private func makeSettings() -> NSWindow {
        let window = EscDismissWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 660),
                                      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L10n.text("ClipStack 设置", en: "ClipStack Settings")
        window.contentMinSize = NSSize(width: 480, height: 520)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ClipStackSettings(
            store: store,
            openInsights: { [weak self] in self?.showInsights() },
            openOnboarding: { [weak self] in self?.showOnboarding() }
        ))
        window.center()
        return window
    }

    private func makeInsights() -> NSWindow {
        let window = EscDismissWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 580),
                                      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L10n.text("ClipStack 存储与使用洞察", en: "ClipStack Insights")
        window.contentMinSize = NSSize(width: 600, height: 480)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: InsightsView(store: store))
        window.center()
        return window
    }
}

private final class EscDismissWindow: NSWindow {
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            cancelOperation(nil)
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard attachedSheet == nil else {
            super.cancelOperation(sender)
            return
        }
        if let textView = firstResponder as? NSTextView, textView.isFieldEditor {
            makeFirstResponder(nil)
            return
        }
        performClose(sender)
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
