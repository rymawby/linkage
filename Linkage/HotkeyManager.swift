import AppKit
import Carbon.HIToolbox

final class HotkeyManager: ObservableObject {
    enum Slot: UInt32 {
        case action = 1
        case history = 2
    }

    private struct Registration {
        var ref: EventHotKeyRef?
        var onTriggered: () -> Void
    }

    private var registrations: [UInt32: Registration] = [:]
    private var eventHandler: EventHandlerRef?

    private static let signature: OSType = 0x4C4E4B47

    func register(slot: Slot, config: HotkeyConfig, onTriggered: @escaping () -> Void) {
        installEventHandlerIfNeeded()
        unregister(slot: slot)

        let carbonModifiers = carbonFlags(from: config.modifierFlags)
        guard carbonModifiers != 0 else { return }

        let hotKeyID = EventHotKeyID(signature: HotkeyManager.signature, id: slot.rawValue)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(config.keyCode),
            carbonModifiers,
            hotKeyID,
            GetEventDispatcherTarget(),
            0,
            &ref
        )

        if status == noErr {
            registrations[slot.rawValue] = Registration(ref: ref, onTriggered: onTriggered)
        } else {
            NSLog("Linkage: RegisterEventHotKey failed for slot \(slot): \(status)")
        }
    }

    func unregister(slot: Slot) {
        if let ref = registrations[slot.rawValue]?.ref {
            UnregisterEventHotKey(ref)
        }
        registrations.removeValue(forKey: slot.rawValue)
    }

    func stop() {
        for slot in registrations.keys {
            if let ref = registrations[slot]?.ref {
                UnregisterEventHotKey(ref)
            }
        }
        registrations.removeAll()

        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }

    fileprivate func fire(slot: UInt32) {
        DispatchQueue.main.async { [weak self] in
            self?.registrations[slot]?.onTriggered()
        }
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetEventDispatcherTarget(),
            hotkeyEventCallback,
            1,
            &eventType,
            selfPtr,
            &eventHandler
        )

        if status != noErr {
            NSLog("Linkage: InstallEventHandler failed: \(status)")
        }
    }

    private func carbonFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var carbon: UInt32 = 0
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        return carbon
    }
}

private func hotkeyEventCallback(
    callRef: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData, let event else { return OSStatus(eventNotHandledErr) }

    var hotkeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotkeyID
    )
    guard status == noErr else { return status }

    let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
    manager.fire(slot: hotkeyID.id)
    return noErr
}
