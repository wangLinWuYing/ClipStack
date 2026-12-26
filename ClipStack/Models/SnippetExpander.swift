import AppKit
import Carbon.HIToolbox
import Foundation

struct SnippetExpansionMatch: Equatable {
    let triggerLength: Int
    let entry: ClipboardEntry
}

/// Pure, unit-testable matcher for TextExpander-style inline snippet triggers (e.g. `;email` + Space).
enum SnippetExpansionMatcher {
    static func match(
        buffer: String,
        prefix: String,
        entries: [ClipboardEntry]
    ) -> SnippetExpansionMatch? {
        let cleanPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrefix.isEmpty, buffer.count > cleanPrefix.count else { return nil }

        let loweredBuffer = buffer.lowercased()
        let loweredPrefix = cleanPrefix.lowercased()
        guard loweredBuffer.contains(loweredPrefix) else { return nil }

        // Sort longest alias first so `;email-work` wins over `;email` if ever overlapping.
        var candidates: [(alias: String, entry: ClipboardEntry)] = []
        for entry in entries {
            guard !entry.isLocked, (entry.kind == .text || entry.kind == .link),
                  let rawAlias = entry.alias?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawAlias.isEmpty else { continue }
            candidates.append((rawAlias, entry))
        }
        guard !candidates.isEmpty else { return nil }
        candidates.sort { $0.alias.count > $1.alias.count }

        for candidate in candidates {
            let fullTrigger = loweredPrefix + candidate.alias.lowercased()
            if loweredBuffer.hasSuffix(fullTrigger) {
                let triggerStartIdx = loweredBuffer.index(loweredBuffer.endIndex, offsetBy: -fullTrigger.count)
                // Require start-of-buffer or whitespace/punctuation boundary before trigger prefix.
                if triggerStartIdx == loweredBuffer.startIndex {
                    return SnippetExpansionMatch(triggerLength: fullTrigger.count, entry: candidate.entry)
                }
                let prevChar = loweredBuffer[loweredBuffer.index(before: triggerStartIdx)]
                if prevChar.isWhitespace || prevChar.isNewline || prevChar == "(" || prevChar == "[" {
                    return SnippetExpansionMatch(triggerLength: fullTrigger.count, entry: candidate.entry)
                }
            }
        }
        return nil
    }
}

/// Monitors global keystrokes (when opt-in enabled & Accessibility granted) to expand `<prefix><alias> + Space` inline.
@MainActor
final class SnippetExpander {
    private var monitor: Any?
    private var buffer = ""
    private var isExpanding = false
    private weak var store: ClipboardStore?

    init(store: ClipboardStore) {
        self.store = store
    }

    func updateEnabled(_ enabled: Bool) {
        if enabled {
            start()
        } else {
            stop()
        }
    }

    func start() {
        guard monitor == nil else { return }
        buffer = ""
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleGlobalKey(event)
            }
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        buffer = ""
    }

    private func handleGlobalKey(_ event: NSEvent) {
        guard !isExpanding,
              let store,
              store.enableSnippetExpansion,
              store.canPaste,
              !NSApp.isActive else { return }

        let front = NSWorkspace.shared.frontmostApplication
        if store.isAppExcluded(name: front?.localizedName, bundleID: front?.bundleIdentifier) {
            buffer = ""
            return
        }

        let mods = event.modifierFlags.intersection([.command, .control, .option])
        if !mods.isEmpty {
            buffer = ""
            return
        }

        let keyCode = Int(event.keyCode)
        switch keyCode {
        case kVK_Delete:
            if !buffer.isEmpty { buffer.removeLast() }
            return
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Escape, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            buffer = ""
            return
        case kVK_Space, kVK_Tab:
            let prefix = store.snippetTriggerPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty,
               buffer.range(of: prefix, options: .caseInsensitive) != nil,
               let hit = SnippetExpansionMatcher.match(
                buffer: buffer,
                prefix: prefix,
                entries: store.entries
               ) {
                buffer = ""
                expand(hit, store: store)
            } else {
                buffer.append(" ")
                trimBuffer()
            }
            return
        default:
            guard let chars = event.characters, !chars.isEmpty else { return }
            buffer.append(chars)
            trimBuffer()
        }
    }

    private func trimBuffer() {
        if buffer.count > 48 {
            buffer = String(buffer.suffix(48))
        }
    }

    private func expand(_ match: SnippetExpansionMatch, store: ClipboardStore) {
        isExpanding = true
        let pasteboard = NSPasteboard.general
        let previousText = pasteboard.string(forType: .string)
        let expanded = TextTransformer.expandTemplate(match.entry.plainTextValue, clipboard: previousText)

        // Erase `<prefix><alias>` plus the trailing Space/Tab delimiter
        let deleteCount = match.triggerLength + 1
        let source = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<deleteCount {
            let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Delete), keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Delete), keyDown: false)
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }

        store.copyRawString(expanded)
        let injectedChangeCount = pasteboard.changeCount

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            let vDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
            let vUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            vDown?.flags = .maskCommand
            vUp?.flags = .maskCommand
            vDown?.post(tap: .cghidEventTap)
            vUp?.post(tap: .cghidEventTap)

            if let alias = match.entry.alias {
                HUDPanelController.shared.show(
                    icon: "text.badge.checkmark",
                    title: L10n.text("已展开短语 \(store.snippetTriggerPrefix)\(alias)", en: "Expanded \(store.snippetTriggerPrefix)\(alias)"),
                    tint: .accentColor,
                    duration: 1.0
                )
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                if let previousText, pasteboard.changeCount == injectedChangeCount {
                    store.copyRawString(previousText)
                }
                self?.isExpanding = false
            }
        }
    }
}
