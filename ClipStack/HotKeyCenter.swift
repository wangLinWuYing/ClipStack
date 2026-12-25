import AppKit
import Carbon.HIToolbox

final class HotKeyCenter {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var localShortcut: Any?
    private var shortcut: HotKeyShortcut
    private let action: () -> Void

    init(shortcut: HotKeyShortcut = .default, action: @escaping () -> Void) {
        self.shortcut = shortcut
        self.action = action
    }

    deinit {
        unregisterCurrentHotKey()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    @discardableResult
    func register(shortcut newShortcut: HotKeyShortcut? = nil) -> Bool {
        if let newShortcut {
            self.shortcut = newShortcut
        }
        unregisterCurrentHotKey()

        let expectedKeyCode = UInt16(shortcut.keyCode)
        let expectedModifiers = shortcut.eventModifierFlags

        // Some keyboard sources deliver an ordinary key event to our key window.
        localShortcut = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == expectedKeyCode,
                  event.modifierFlags.intersection([.command, .shift, .option, .control]) == expectedModifiers
            else { return event }
            if !event.isARepeat { self?.action() }
            return nil
        }

        if eventHandlerRef == nil {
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

                    guard hotKeyID.signature == OSType("CLIP"), hotKeyID.id == 1 else {
                        return OSStatus(eventNotHandledErr)
                    }
                    let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                    DispatchQueue.main.async {
                        center.action()
                    }
                    return noErr
                },
                1,
                &eventType,
                selfPointer,
                &eventHandlerRef
            )
            guard installed == noErr else { return false }
        }

        let hotKeyID = EventHotKeyID(signature: OSType("CLIP"), id: 1)
        return RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        ) == noErr
    }

    private func unregisterCurrentHotKey() {
        if let localShortcut {
            NSEvent.removeMonitor(localShortcut)
            self.localShortcut = nil
        }
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
    }
}

private extension OSType {
    init(_ string: String) {
        self = string.utf8.reduce(0) { ($0 << 8) + OSType($1) }
    }
}
