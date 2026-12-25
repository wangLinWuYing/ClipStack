import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Combine

@MainActor
final class ClipboardStore: ObservableObject {
    @Published private(set) var entries: [ClipboardEntry] = []
    @Published var hotKeyRegistered = false
    private let pasteboard = NSPasteboard.general
    private let storageKey = "clipstack.history.v1"
    private let maxEntries = 200
    private var timer: Timer?
    private var lastChangeCount = NSPasteboard.general.changeCount

    func results(search: String, kind: ClipboardEntryKind?, favoritesOnly: Bool) -> [ClipboardEntry] {
        let terms = search
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
        return entries.filter { entry in
            guard (!favoritesOnly || entry.isFavorite), kind == nil || kind == entry.kind else { return false }
            if terms.isEmpty { return true }
            let content = entry.searchableText
            return terms.allSatisfy { content.contains($0) }
        }
    }

    init() {
        load()
    }

    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
    }

    func pollPasteboard() {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        guard let entry = readCurrentPasteboardEntry() else { return }
        add(entry)
    }

    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        add(ClipboardEntry(kind: .text, text: text, sourceApp: currentSourceAppName()))
    }

    func add(_ entry: ClipboardEntry) {
        if let first = entries.first, first.duplicateKey == entry.duplicateKey {
            return
        }

        entries.removeAll { $0.duplicateKey == entry.duplicateKey && !$0.isFavorite }
        entries.insert(entry, at: 0)

        if entries.count > maxEntries {
            let favorites = entries.filter(\.isFavorite)
            let regularLimit = max(0, maxEntries - favorites.count)
            let regular = entries.filter { !$0.isFavorite }.prefix(regularLimit)
            entries = favorites + regular
        }

        save()
    }

    func copy(_ entry: ClipboardEntry) {
        pasteboard.clearContents()
        write(entry)
        lastChangeCount = pasteboard.changeCount
    }

    var canPaste: Bool { AXIsProcessTrusted() }

    func paste(_ entry: ClipboardEntry, into app: NSRunningApplication?) {
        copy(entry)
        guard let app, !app.isTerminated else { return }
        if !app.isActive { app.activate() }
        guard canPaste else { return }
        let changeCount = lastChangeCount
        // Never send Cmd-V to an unrelated app if focus changed during dismissal.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self, self.pasteboard.changeCount == changeCount,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  !NSApp.isActive else { return }
            self.simulatePaste()
        }
    }

    func toggleFavorite(_ entry: ClipboardEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].isFavorite.toggle()
        save()
    }

    func delete(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clearNonFavorites() {
        entries.removeAll { !$0.isFavorite }
        save()
    }

    func countsByKind() -> [ClipboardEntryKind: Int] {
        Dictionary(grouping: entries, by: \.kind).mapValues(\.count)
    }

    func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func simulatePaste() {
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func readCurrentPasteboardEntry() -> ClipboardEntry? {
        let sourceApp = currentSourceAppName()

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL], !urls.isEmpty {
            return ClipboardEntry(kind: .file, fileURLs: urls.map { $0 as URL }, sourceApp: sourceApp)
        }

        if let color = NSColor(from: pasteboard) {
            return ClipboardEntry(kind: .color, colorHex: color.clipStackHexString, sourceApp: sourceApp)
        }

        if let image = NSImage(pasteboard: pasteboard), let data = image.pngData {
            return ClipboardEntry(kind: .image, imageData: data, sourceApp: sourceApp)
        }

        guard let text = pasteboard.string(forType: .string) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let colorHex = text.detectedHexColor {
            return ClipboardEntry(kind: .color, text: text, colorHex: colorHex, sourceApp: sourceApp)
        }

        return ClipboardEntry(kind: .text, text: text, sourceApp: sourceApp)
    }

    private func write(_ entry: ClipboardEntry) {
        switch entry.kind {
        case .text:
            pasteboard.setString(entry.text ?? "", forType: .string)
        case .image:
            guard let image = entry.image else { return }
            pasteboard.writeObjects([image])
        case .file:
            pasteboard.writeObjects(entry.fileURLs as [NSURL])
        case .color:
            if let colorHex = entry.colorHex, let color = NSColor(hexString: colorHex) {
                color.write(to: pasteboard)
                pasteboard.setString(colorHex, forType: .string)
            } else {
                pasteboard.setString(entry.text ?? "", forType: .string)
            }
        }
    }

    private func currentSourceAppName() -> String? {
        NSWorkspace.shared.frontmostApplication?.localizedName
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return }
        do {
            entries = try JSONDecoder().decode([ClipboardEntry].self, from: data)
        } catch {
            entries = []
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

private extension NSImage {
    var pngData: Data? {
        guard let tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffRepresentation) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}

private extension String {
    var detectedHexColor: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^#?[0-9a-fA-F]{6}$"#
        guard trimmed.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return trimmed.hasPrefix("#") ? trimmed.uppercased() : "#\(trimmed.uppercased())"
    }
}
