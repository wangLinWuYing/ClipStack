import AppKit
import SwiftUI
import Carbon.HIToolbox

/// Each window owns its field and keyboard handling. Plain numbers are shortcuts
/// until the user begins editing, including when the IME is composing text.
struct PanelSearch: NSViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    let quick: Bool
    var isSuspended: Bool = false
    let move: (Int) -> Void
    let choose: (Int?, Bool) -> Void
    let escape: () -> Void
    var quickLook: (() -> Void)? = nil
    var deleteSelected: (() -> Void)? = nil
    var toggleFavoriteSelected: (() -> Void)? = nil
    var selectBoard: ((Int) -> Void)? = nil
    var toggleQuickPreview: (() -> Void)? = nil
    var openActionPalette: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.placeholderString = L10n.text("搜索剪贴板", en: "Search clipboard")
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: quick ? 19 : 14)
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.delegate = context.coordinator
        context.coordinator.install(field)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.owner = self
        field.placeholderString = L10n.text("搜索剪贴板", en: "Search clipboard")
        if field.stringValue != text, (field.currentEditor() as? NSTextView)?.hasMarkedText() != true {
            field.stringValue = text
        }
    }

    static func dismantleNSView(_ field: NSTextField, coordinator: Coordinator) {
        coordinator.remove()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: PanelSearch
        private var monitor: Any?

        init(_ owner: PanelSearch) { self.owner = owner }

        func controlTextDidBeginEditing(_ notification: Notification) { owner.focused = true }
        func controlTextDidEndEditing(_ notification: Notification) { owner.focused = false }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { owner.text = field.stringValue }
        }

        func install(_ field: NSTextField) {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self, weak field] event in
                guard let self, let field, let window = field.window,
                      window.isKeyWindow, event.window === window, window.attachedSheet == nil else { return event }
                if self.owner.isSuspended { return event }
                if event.type == .leftMouseDown {
                    if field.currentEditor() != nil,
                       !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
                        window.makeFirstResponder(nil)
                    }
                    return event
                }
                // Never hijack keystrokes when another NSTextView (e.g. inline editor or palette TextField) has focus.
                if let responder = window.firstResponder as? NSTextView,
                   responder !== field.currentEditor() {
                    return event
                }
                return self.handle(event, in: window, field: field) ? nil : event
            }
        }

        private func handle(_ event: NSEvent, in window: NSWindow, field: NSTextField) -> Bool {
            let editor = field.currentEditor() as? NSTextView
            if editor?.hasMarkedText() == true { return false }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = Int(event.keyCode)
            if modifiers == .command {
                if event.charactersIgnoringModifiers?.lowercased() == "f" {
                    field.selectText(nil)
                    return true
                }
                if event.charactersIgnoringModifiers?.lowercased() == "k", let openPalette = owner.openActionPalette {
                    openPalette()
                    return true
                }
                if key == kVK_Delete, editor == nil, let deleteSelected = owner.deleteSelected {
                    deleteSelected()
                    return true
                }
                if event.charactersIgnoringModifiers?.lowercased() == "d", let toggleFav = owner.toggleFavoriteSelected {
                    toggleFav()
                    return true
                }
                if !owner.quick, let digit = Int(event.charactersIgnoringModifiers ?? ""), (1...5).contains(digit),
                   let selectBoard = owner.selectBoard {
                    selectBoard(digit - 1)
                    return true
                }
            }
            guard modifiers.isEmpty || modifiers == .shift else { return false }
            if modifiers == .shift, (key == kVK_Return || key == kVK_ANSI_KeypadEnter) {
                owner.choose(nil, true)
                return true
            }
            if modifiers.isEmpty {
                switch key {
                case kVK_Escape: owner.escape()
                case kVK_UpArrow: owner.move(-1)
                case kVK_DownArrow: owner.move(1)
                case kVK_LeftArrow where editor == nil: owner.move(-1)
                case kVK_RightArrow where editor == nil: owner.move(1)
                case kVK_Space where !owner.quick && editor == nil:
                    if let quickLook = owner.quickLook {
                        quickLook()
                        return true
                    }
                    return false
                case kVK_Tab where owner.quick:
                    if let togglePreview = owner.toggleQuickPreview {
                        togglePreview()
                        return true
                    }
                    return false
                case kVK_Return, kVK_ANSI_KeypadEnter: owner.choose(nil, false)
                default:
                    guard editor == nil else { return false }
                    if let number = Int(event.charactersIgnoringModifiers ?? ""), (1...9).contains(number) {
                        owner.choose(number - 1, false)
                    } else {
                        return startSearch(event, field: field, window: window)
                    }
                }
                return true
            }
            return editor == nil && startSearch(event, field: field, window: window)
        }

        private func startSearch(_ event: NSEvent, field: NSTextField, window: NSWindow) -> Bool {
            guard let scalar = event.characters?.unicodeScalars.first, scalar.value >= 32,
                  scalar.value != 127, !(0xF700...0xF8FF).contains(scalar.value),
                  window.makeFirstResponder(field), let editor = field.currentEditor() else { return false }
            editor.keyDown(with: event)
            return true
        }

        func remove() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
