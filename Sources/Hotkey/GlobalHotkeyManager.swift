import Carbon
import Cocoa

public final class GlobalHotkeyManager {
    public struct Hotkey: Equatable, Codable {
        public var keyCode: UInt32
        public var modifiers: UInt32

        public init(keyCode: UInt32, modifiers: UInt32) {
            self.keyCode = keyCode
            self.modifiers = modifiers
        }
    }

    public typealias Handler = () -> Void

    private var hotkeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private var handler: Handler?

    public init() {}

    deinit {
        unregister()
    }

    public func register(_ hotkey: Hotkey, handler: @escaping Handler) {
        unregister()

        self.handler = handler

        let eventHotKeyID = EventHotKeyID(signature: "WHPR".fourCharCode,
                                          id: 1)

        let eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: OSType(kEventHotKeyPressed))

        let callback: EventHandlerUPP = { _, _, userData in
            guard let userData else { return noErr }
            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            manager.invokeHandler()
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), callback, 1, [eventSpec], Unmanaged.passUnretained(self).toOpaque(), &eventHandler)

        RegisterEventHotKey(hotkey.keyCode,
                            hotkey.modifiers,
                            eventHotKeyID,
                            GetApplicationEventTarget(),
                            0,
                            &hotkeyRef)
    }

    public func unregister() {
        if let hotkeyRef {
            UnregisterEventHotKey(hotkeyRef)
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
        hotkeyRef = nil
        eventHandler = nil
        handler = nil
    }

    private func invokeHandler() {
        handler?()
    }
}

private extension String {
    var fourCharCode: UInt32 {
        var result: UInt32 = 0
        for scalar in unicodeScalars {
            result = (result << 8) + UInt32(scalar.value)
        }
        return result
    }
}
