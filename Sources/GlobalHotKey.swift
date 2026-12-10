// Floating Camera — MIT License. See LICENSE.

import Carbon.HIToolbox
import Foundation

private let floatingCameraHotKeySignature: OSType = 0x4643414D // "FCAM"

final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let callback: () -> Void
    private let keyCode: UInt32
    private let id: UInt32

    init(keyCode: UInt32 = UInt32(kVK_ANSI_H), id: UInt32 = 1, callback: @escaping () -> Void) {
        self.keyCode = keyCode
        self.id = id
        self.callback = callback
    }

    deinit {
        unregister()
    }

    func register() {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: OSType(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        var handler: EventHandlerRef?

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else {
                    return OSStatus(eventNotHandledErr)
                }

                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr,
                      hotKeyID.signature == floatingCameraHotKeySignature
                else {
                    return OSStatus(eventNotHandledErr)
                }

                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                guard hotKeyID.id == hotKey.id else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async {
                    hotKey.callback()
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &handler
        )

        guard handlerStatus == noErr else {
            NSLog("Floating Camera: failed to install hot key handler (%d)", handlerStatus)
            return
        }
        eventHandlerRef = handler

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(
            signature: floatingCameraHotKeySignature,
            id: id
        )
        let registerStatus = RegisterEventHotKey(
            keyCode,
            UInt32(controlKey | optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard registerStatus == noErr else {
            NSLog("Floating Camera: failed to register hot key (%d)", registerStatus)
            unregister()
            return
        }
        hotKeyRef = ref
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil

        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
        eventHandlerRef = nil
    }
}
