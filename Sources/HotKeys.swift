import Carbon.HIToolbox

/// ほかのアプリが前面にあっても効くショートカット。アクセシビリティの許可は要らない。
final class HotKeys {
    private var actions: [UInt32: () -> Void] = [:]
    private var references: [EventHotKeyRef?] = []

    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event = event, let context = context else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard status == noErr else { return status }
            Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().actions[hotKey.id]?()
            return noErr
        }, 1, &type, context, nil)
    }

    /// Control + Option + 指定キー
    func add(_ keyCode: Int, action: @escaping () -> Void) {
        let id = UInt32(actions.count + 1)
        actions[id] = action
        var reference: EventHotKeyRef?
        RegisterEventHotKey(
            UInt32(keyCode), UInt32(controlKey | optionKey),
            EventHotKeyID(signature: 0x4D545250, id: id),
            GetApplicationEventTarget(), 0, &reference)
        references.append(reference)
    }
}
