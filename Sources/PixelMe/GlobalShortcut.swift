import Carbon

@MainActor
final class GlobalShortcut {
    nonisolated private static let signature = OSType(0x504D4541) // PMEA
    nonisolated private static let identifier: UInt32 = 1
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    var isRegistered: Bool { hotKey != nil }

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func start() {
        guard !isRegistered else { return }
        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(target, Self.handlePress, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return }

        let id = EventHotKeyID(signature: Self.signature, id: Self.identifier)
        let result = RegisterEventHotKey(
            UInt32(kVK_ANSI_M), UInt32(controlKey | shiftKey), id, target, OptionBits(kEventHotKeyExclusive), &hotKey
        )
        if result != noErr { stop() }
    }

    func stop() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
    }

    private static let handlePress: EventHandlerUPP = { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        guard status == noErr, id.signature == GlobalShortcut.signature, id.id == GlobalShortcut.identifier else {
            return OSStatus(eventNotHandledErr)
        }
        let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
        return MainActor.assumeIsolated {
            shortcut.action()
            return noErr
        }
    }
}
