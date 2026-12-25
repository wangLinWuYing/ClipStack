import AppKit
import Carbon.HIToolbox

final class HotKeyCenter {
    enum Slot: UInt32, CaseIterable {
        case quickPanel = 1
        case pasteStackNext = 2
    }

    private struct Registration {
        var shortcut: HotKeyShortcut
        var hotKeyRef: EventHotKeyRef?
        var localMonitor: Any?
        var action: () -> Void
    }

    private var registrations: [Slot: Registration] = [:]
    private var eventHandlerRef: EventHandlerRef?

    init() {}

    deinit {
        for slot in Slot.allCases {
            unregister(slot: slot)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    @discardableResult
    func register(slot: Slot, shortcut: HotKeyShortcut, action: @escaping () -> Void) -> Bool {
        unregister(slot: slot)
        guard ensureEventHandlerInstalled() else { return false }

        let expectedKeyCode = UInt16(shortcut.keyCode)
        let expectedModifiers = shortcut.eventModifierFlags

        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == expectedKeyCode,
                  event.modifierFlags.intersection([.command, .shift, .option, .control]) == expectedModifiers
            else { return event }
            if !event.isARepeat { action() }
            return nil
        }

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType("CLIP"), id: slot.rawValue)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        registrations[slot] = Registration(
            shortcut: shortcut,
            hotKeyRef: ref,
            localMonitor: monitor,
            action: action
        )
        return status == noErr
    }

    func unregister(slot: Slot) {
        guard let existing = registrations.removeValue(forKey: slot) else { return }
        if let monitor = existing.localMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let ref = existing.hotKeyRef {
            UnregisterEventHotKey(ref)
        }
    }

    private func handleHotKeyID(_ id: UInt32) {
        guard let slot = Slot(rawValue: id), let reg = registrations[slot] else { return }
        reg.action()
    }

    private func ensureEventHandlerInstalled() -> Bool {
        if eventHandlerRef != nil { return true }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPointer = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

        let installed = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return noErr }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )

                guard hotKeyID.signature == OSType("CLIP") else {
                    return OSStatus(eventNotHandledErr)
                }
                let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                let id = hotKeyID.id
                DispatchQueue.main.async {
                    center.handleHotKeyID(id)
                }
                return noErr
            },
            1,
            &eventType,
            selfPointer,
            &eventHandlerRef
        )
        return installed == noErr
    }
}

private extension OSType {
    init(_ string: String) {
        self = string.utf8.reduce(0) { ($0 << 8) + OSType($1) }
    }
}
