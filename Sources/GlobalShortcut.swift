import Carbon
import Foundation

final class GlobalShortcut {
    private static var nextID: UInt32 = 0
    let identifier: EventHotKeyID
    private let keyCode: UInt32
    private let modifiers: UInt32
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    var isRegistered: Bool { hotKey != nil }

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        Self.nextID &+= 1
        identifier = EventHotKeyID(signature: 0x4F505453, id: Self.nextID)
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.action = action
    }

    func start() throws {
        guard !isRegistered else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            return shortcut.handle(event)
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, context, &eventHandler)
        guard handlerStatus == noErr else {
            stop()
            throw registrationError(handlerStatus)
        }
        let status = RegisterEventHotKey(keyCode, modifiers, identifier, GetApplicationEventTarget(), 0, &hotKey)
        guard status == noErr else {
            stop()
            throw registrationError(status)
        }
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var received = EventHotKeyID()
        let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &received)
        guard status == noErr, received.signature == identifier.signature, received.id == identifier.id else {
            return OSStatus(eventNotHandledErr)
        }
        action()
        return noErr
    }

    private func registrationError(_ status: OSStatus) -> CompanionError {
        if status == OSStatus(eventHotKeyExistsErr) {
            return .message("这个快捷键已被其他应用占用，未能启用全局快捷键。")
        }
        return .message("全局快捷键注册失败（\(status)）。")
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        if let eventHandler { RemoveEventHandler(eventHandler) }
        eventHandler = nil
    }

    deinit { stop() }
}
