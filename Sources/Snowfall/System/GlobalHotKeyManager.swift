import Foundation
import Carbon

@MainActor
final class GlobalHotKeyManager {
    enum Action: UInt32 {
        case toggleWorkshop = 1
        case toggleSnow = 2
        case triggerGust = 3
        case triggerPlow = 4
    }

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private let handler: @MainActor (Action) -> Void

    init(handler: @escaping @MainActor (Action) -> Void) {
        self.handler = handler
        installHandler()
        registerHotKeys()
    }

    deinit {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            if err == noErr, let action = Action(rawValue: hotKeyID.id) {
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        manager.handler(action)
                    }
                }
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    private func registerHotKeys() {
        let signature: OSType = 0x534E4F57 // 'SNOW'
        let modifiers = UInt32(optionKey | cmdKey)

        let bindings: [(UInt32, Action)] = [
            (UInt32(kVK_ANSI_S), .toggleWorkshop), // ⌥⌘S
            (UInt32(kVK_ANSI_F), .toggleSnow),     // ⌥⌘F
            (UInt32(kVK_ANSI_G), .triggerGust),    // ⌥⌘G
            (UInt32(kVK_ANSI_P), .triggerPlow)     // ⌥⌘P
        ]

        for (keyCode, action) in bindings {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: signature, id: action.rawValue)
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                hkID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            }
        }
    }
}
