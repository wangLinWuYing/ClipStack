import AppKit
import SwiftUI

/// Non-activating, click-through frosted HUD pill shown briefly for global shortcuts and state toggles.
@MainActor
final class HUDPanelController {
    static let shared = HUDPanelController()

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var presentationToken: UInt64 = 0

    func show(icon: String, title: String, subtitle: String? = nil, tint: Color = .accentColor, duration: Double = 1.4) {
        DispatchQueue.main.async { [weak self] in
            self?.presentHUD(icon: icon, title: title, subtitle: subtitle, tint: tint, duration: duration)
        }
    }

    private func presentHUD(icon: String, title: String, subtitle: String?, tint: Color, duration: Double) {
        dismissTask?.cancel()
        presentationToken &+= 1
        let token = presentationToken

        let content = HUDPillView(icon: icon, title: title, subtitle: subtitle, tint: tint)
        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        let fitting = hosting.fittingSize
        let width = max(190, min(ceil(fitting.width) + 8, 380))
        let height = max(44, ceil(fitting.height) + 4)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: height)
        hosting.autoresizingMask = [.width, .height]

        let hudPanel: NSPanel
        if let existing = panel {
            hudPanel = existing
            hudPanel.contentView = hosting
        } else {
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.level = .statusBar
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.ignoresMouseEvents = true
            created.hidesOnDeactivate = false
            created.contentView = hosting
            panel = created
            hudPanel = created
        }

        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            let x = visible.midX - width / 2
            let y = visible.minY + 72
            hudPanel.setFrame(NSRect(x: x, y: y, width: width, height: height).integral, display: true)
        }

        hudPanel.alphaValue = 0
        hudPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            hudPanel.animator().alphaValue = 1
        }

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self, self.presentationToken == token, let current = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                current.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor in
                    guard let self, self.presentationToken == token else { return }
                    current.orderOut(nil)
                }
            })
        }
    }
}

private struct HUDPillView: View {
    let icon: String
    let title: String
    let subtitle: String?
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1))
    }
}
