//
//  HotkeyManager.swift
//  AgentUsesComputer
//
//  Carbon RegisterEventHotKey wrapper for global hotkey support.
//  Default: ⌃Space (Control+Space). On press, fires onPress callback.
//

import AppKit
import Carbon.HIToolbox

@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()

    private var hotkeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onPress: (() -> Void)?

    /// Hotkey signature constants (Carbon requires unique signatures per hotkey)
    private let hotkeySignature: OSType = OSType(0x4155434B) // 'AUCK' = Agent Uses Computer Key
    private let hotkeyID: UInt32 = 1

    private init() {}

    /// Register the global hotkey. Default = ⌃Space.
    /// - Parameters:
    ///   - keyCode: Virtual key code (default kVK_Space = 49)
    ///   - modifiers: Carbon modifier mask (default controlKey)
    ///   - onPress: Callback fired on the main thread when the hotkey is pressed.
    @discardableResult
    func register(
        keyCode: UInt32 = UInt32(kVK_Space),
        modifiers: UInt32 = UInt32(controlKey),
        onPress: @escaping () -> Void
    ) -> Bool {
        unregister() // safe to call when nothing's registered

        self.onPress = onPress

        // Install the event handler that dispatches all hotkey presses
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind:  UInt32(kEventHotKeyPressed)
        )

        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, eventRef, userData) -> OSStatus in
                guard let userData, let eventRef else { return OSStatus(eventNotHandledErr) }
                let mgr = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()

                var hotkeyID = EventHotKeyID()
                let status = GetEventParameter(
                    eventRef,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotkeyID
                )
                guard status == noErr else { return status }

                // Dispatch to main actor
                Task { @MainActor in
                    mgr.onPress?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPointer,
            &eventHandlerRef
        )

        guard handlerStatus == noErr else {
            NSLog("HotkeyManager: failed to install handler (status \(handlerStatus)).")
            self.onPress = nil
            return false
        }

        // Register the hotkey itself
        let hotKeyID = EventHotKeyID(signature: hotkeySignature, id: hotkeyID)
        let registerStatus = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotkeyRef
        )

        if registerStatus != noErr {
            NSLog("HotkeyManager: failed to register hotkey (status \(registerStatus)). \(self.hotkeySignature) \(modifiers) \(keyCode)")
            unregister()
            return false
        }

        return true
    }

    /// Unregister and tear down. Safe to call multiple times.
    func unregister() {
        if let hotkeyRef {
            UnregisterEventHotKey(hotkeyRef)
            self.hotkeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        self.onPress = nil
    }

    deinit {
        if let hotkeyRef { UnregisterEventHotKey(hotkeyRef) }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }
}
