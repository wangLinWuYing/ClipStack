import AppKit
import SwiftUI

/// Manages always-on-top floating "Pin to Screen" windows (Snipaste-style image pins & sticky code/text notes).
@MainActor
final class PinWindowController {
    static let shared = PinWindowController()

    private var panels: [UUID: NSPanel] = [:]

    func pin(_ entry: ClipboardEntry, storage: ClipboardStorage, onCopy: @escaping () -> Void) {
        if let existing = panels[entry.id] {
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let initialSize = defaultSize(for: entry, storage: storage)
        let panel = PinnedFloatingPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.minSize = NSSize(width: 200, height: 120)

        let entryID = entry.id
        let view = PinnedEntryView(
            entry: entry,
            image: entry.resolveImage(from: storage),
            onCopy: onCopy,
            onOpacityChange: { [weak panel] alpha in
                panel?.alphaValue = alpha
            },
            onClose: { [weak self] in
                self?.close(id: entryID)
            }
        )
        panel.contentView = NSHostingView(rootView: view)
        panel.onEscape = { [weak self] in
            self?.close(id: entryID)
        }

        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            let cascadeOffset = CGFloat(panels.count % 6) * 26
            let x = visible.midX - initialSize.width / 2 + cascadeOffset
            let y = visible.midY - initialSize.height / 2 - cascadeOffset
            panel.setFrame(NSRect(x: x, y: y, width: initialSize.width, height: initialSize.height).integral, display: false)
        }

        panels[entryID] = panel
        panel.orderFrontRegardless()
    }

    func close(id: UUID) {
        guard let panel = panels.removeValue(forKey: id) else { return }
        panel.orderOut(nil)
    }

    func closeAll() {
        for panel in panels.values {
            panel.orderOut(nil)
        }
        panels.removeAll()
    }

    private func defaultSize(for entry: ClipboardEntry, storage: ClipboardStorage) -> NSSize {
        switch entry.kind {
        case .image:
            if let img = entry.resolveImage(from: storage), img.size.width > 0, img.size.height > 0 {
                let maxDim: CGFloat = 460
                let scale = min(1.0, maxDim / max(img.size.width, img.size.height))
                return NSSize(
                    width: max(220, round(img.size.width * scale)),
                    height: max(150, round(img.size.height * scale))
                )
            }
            return NSSize(width: 360, height: 260)
        case .color:
            return NSSize(width: 280, height: 220)
        default:
            return NSSize(width: 380, height: 260)
        }
    }
}

private final class PinnedFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

private struct PinnedEntryView: View {
    let entry: ClipboardEntry
    let image: NSImage?
    let onCopy: () -> Void
    let onOpacityChange: (CGFloat) -> Void
    let onClose: () -> Void

    @State private var hovered = false
    @State private var opacityValue: CGFloat = 0.96
    @State private var copied = false

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if entry.kind == .image, let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.06))
                } else if entry.kind == .color, let color = NSColor(hexString: entry.colorHex ?? "") {
                    VStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(nsColor: color))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Text(entry.colorHex ?? "")
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .padding(14)
                    .background(.regularMaterial)
                } else {
                    ScrollView {
                        let text = entry.detailText
                        if entry.kind == .text, TextTransformer.looksLikeCode(text) {
                            Text(SyntaxHighlighter.highlightBlock(text))
                                .font(.system(size: 12.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .padding(.top, 24)
                        } else {
                            Text(verbatim: text)
                                .font(.system(size: 13.5))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .padding(.top, 24)
                        }
                    }
                    .background(.regularMaterial)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if hovered {
                HStack(spacing: 8) {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                    Text(entry.sourceApp ?? entry.kind.title)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Button {
                        opacityValue = max(0.35, opacityValue - 0.15)
                        onOpacityChange(opacityValue)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .help(L10n.text("降低透明度", en: "Decrease Opacity"))

                    Button {
                        opacityValue = min(1.0, opacityValue + 0.15)
                        onOpacityChange(opacityValue)
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                    .help(L10n.text("提高透明度", en: "Increase Opacity"))

                    Button {
                        onCopy()
                        copied = true
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied ? .green : .primary)
                    }
                    .help(L10n.text("复制", en: "Copy"))

                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .help(entry.kind == .image ? L10n.text("关闭贴图（Esc 或双击）", en: "Close Pin (Esc or Double-Click)") : L10n.text("关闭浮窗（Esc）", en: "Close Pin (Esc)"))
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial)
                .transition(.opacity)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.26), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .onHover { hovered = $0 }
        .onTapGesture(count: 2) {
            if entry.kind == .image { onClose() }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { copied = false }
        }
    }
}
