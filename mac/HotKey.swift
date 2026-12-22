import AppKit
import Carbon.HIToolbox

final class HotKey {
    static var names: [String] { ["⌥ F7", "⌃ ⇧ 4", "⌥ ⇧ A", L("已关闭"), "F7"] }
    private var registration: EventHotKeyRef?
    private var listener: EventHandlerRef?
    private let callback: () -> Void
    private var localKeys: Any?
    private var lastFire: TimeInterval = 0
    private static let codes = [kVK_F7, kVK_ANSI_4, kVK_ANSI_A, 0, kVK_F7]
    private static let modifiers: [NSEvent.ModifierFlags] = [.option, [.control, .shift], [.option, .shift], [], []]
    private func fire() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFire > 0.26, NSApp.modalWindow == nil else { return }
        lastFire = now
        callback()
    }
    private(set) var active = 3
    init(_ callback: @escaping () -> Void) {
        self.callback = callback
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, data in
                var key = EventHotKeyID()
                guard let event, let data,
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                    key.signature == 0x4A50_3230
                else { return OSStatus(eventNotHandledErr) }
                let object = Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue()
                DispatchQueue.main.async { object.fire() }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &listener)
        // Some AppKit controls receive function keys directly while the console has focus.
        // Share the same command as the registered system-wide shortcut.
        localKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.active != 3, !event.isARepeat,
                Int(event.keyCode) == Self.codes[self.active],
                event.modifierFlags.intersection([.shift, .control, .option, .command]) == Self.modifiers[self.active]
            else { return event }
            DispatchQueue.main.async { self.fire() }
            return nil
        }
    }
    func set(_ selected: Int) -> Bool {
        if selected == active { return true }
        var pending: EventHotKeyRef?
        if selected != 3 {
            guard (0...4).contains(selected), listener != nil else { return false }
            let modifiers = [optionKey, controlKey | shiftKey, optionKey | shiftKey, 0, 0]
            let id = EventHotKeyID(signature: 0x4A50_3230, id: UInt32(selected + 1))
            guard
                RegisterEventHotKey(
                    UInt32(Self.codes[selected]), UInt32(modifiers[selected]), id,
                    GetApplicationEventTarget(), 0, &pending) == noErr
            else { return false }
        }
        if let registration { UnregisterEventHotKey(registration) }
        registration = pending
        active = selected
        return true
    }
    deinit {
        if let localKeys { NSEvent.removeMonitor(localKeys) }
        if let registration { UnregisterEventHotKey(registration) }
        if let listener { RemoveEventHandler(listener) }
    }
}
