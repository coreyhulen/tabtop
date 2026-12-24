// SPDX-License-Identifier: MIT

import Carbon.HIToolbox
import Foundation
import TileCore

final class HotKeys {
    private var references: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var registered: [ShortcutAction] = []
    private let onAction: (ShortcutAction, Int) -> Void
    private(set) var failed: [Shortcut] = []

    init(onAction: @escaping (ShortcutAction, Int) -> Void) {
        self.onAction = onAction
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, context in
            var id = EventHotKeyID()
            guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                                 nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            guard keys.registered.indices.contains(Int(id.id)) else { return OSStatus(eventNotHandledErr) }
            keys.onAction(keys.registered[Int(id.id)], HotKeys.modifierTimeline().changes(before: GetEventTime(event)))
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ shortcuts: Shortcuts) {
        unregister()
        failed = []
        registered = shortcuts.all.map(\.action)
        for (index, entry) in shortcuts.all.enumerated() {
            if let reference = Self.register(entry.shortcut, id: index) { references.append(reference) } else { failed.append(entry.shortcut) }
        }
    }

    func unregister() {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
    }

    private static func register(_ shortcut: Shortcut, id: Int) -> EventHotKeyRef? {
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x54_42_54_50, id: UInt32(id))
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers.rawValue), id,
                                         GetApplicationEventTarget(), 0, &reference)
        return status == noErr ? reference : nil
    }

    static func modifierTimeline() -> ModifierTimeline {
        let elapsed = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged)
        return ModifierTimeline(changes: Int(CGEventSource.counterForEventType(.combinedSessionState, eventType: .flagsChanged)),
                                lastChange: GetCurrentEventTime() - elapsed)
    }

    static func accepts(_ shortcut: Shortcut) -> Bool {
        guard let reference = register(shortcut, id: 10_000) else { return false }
        UnregisterEventHotKey(reference)
        return true
    }

    static func usedByMacOS() -> Set<Shortcut> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int,
                  let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            let known: Shortcut.Modifiers = [.command, .control, .option, .shift]
            return Shortcut(code, Shortcut.Modifiers(rawValue: modifiers).intersection(known))
        })
    }

    deinit {
        unregister()
        if let handler { RemoveEventHandler(handler) }
    }
}
