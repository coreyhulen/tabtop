import Carbon.HIToolbox
import Foundation
import TileCore

enum HotKeyAction: Equatable {
    case goTo(Int), last, next, previous, newTab, closeTab, reopen, moveRight, moveLeft, send(Int)
    case maximize, float, nextLayout, evenOut, focus(Side), swap(Side), desktop
}

struct HotKey {
    let action: HotKeyAction
    let keyCode: Int
    let modifiers: Int
    let label: String

    static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8]

    static let all: [HotKey] = {
        let base = controlKey | cmdKey
        let option = base | optionKey
        let shift = base | shiftKey
        var keys = digits.enumerated().flatMap { index, code in
            [HotKey(action: .goTo(index + 1), keyCode: code, modifiers: base, label: "⌃⌘\(index + 1)"),
             HotKey(action: .send(index + 1), keyCode: code, modifiers: option, label: "⌃⌥⌘\(index + 1)")]
        }
        keys += [
            HotKey(action: .maximize, keyCode: kVK_Return, modifiers: base, label: "⌃⌘Return"),
            HotKey(action: .float, keyCode: kVK_ANSI_P, modifiers: base, label: "⌃⌘P"),
            HotKey(action: .nextLayout, keyCode: kVK_ANSI_L, modifiers: base, label: "⌃⌘L"),
            HotKey(action: .evenOut, keyCode: kVK_ANSI_E, modifiers: base, label: "⌃⌘E"),
            HotKey(action: .desktop, keyCode: kVK_ANSI_D, modifiers: option, label: "⌃⌥⌘D"),
            HotKey(action: .last, keyCode: kVK_ANSI_9, modifiers: base, label: "⌃⌘9"),
            HotKey(action: .next, keyCode: kVK_RightArrow, modifiers: option, label: "⌃⌥⌘→"),
            HotKey(action: .previous, keyCode: kVK_LeftArrow, modifiers: option, label: "⌃⌥⌘←"),
            HotKey(action: .newTab, keyCode: kVK_ANSI_T, modifiers: base, label: "⌃⌘T"),
            HotKey(action: .closeTab, keyCode: kVK_ANSI_W, modifiers: base, label: "⌃⌘W"),
            HotKey(action: .reopen, keyCode: kVK_ANSI_T, modifiers: shift, label: "⌃⇧⌘T"),
            HotKey(action: .moveRight, keyCode: kVK_PageDown, modifiers: shift, label: "⌃⇧⌘PageDown"),
            HotKey(action: .moveLeft, keyCode: kVK_PageUp, modifiers: shift, label: "⌃⇧⌘PageUp"),
        ]
        let arrows: [(Side, Int, String)] = [(.left, kVK_LeftArrow, "←"), (.right, kVK_RightArrow, "→"),
                                             (.up, kVK_UpArrow, "↑"), (.down, kVK_DownArrow, "↓")]
        keys += arrows.flatMap { side, code, symbol in
            [HotKey(action: .focus(side), keyCode: code, modifiers: base, label: "⌃⌘\(symbol)"),
             HotKey(action: .swap(side), keyCode: code, modifiers: shift, label: "⌃⇧⌘\(symbol)")]
        }
        return keys
    }()
}

final class HotKeys {
    private var references: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private let onAction: (HotKeyAction) -> Void
    private(set) var failed: [String] = []

    init(onAction: @escaping (HotKeyAction) -> Void) {
        self.onAction = onAction
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, context in
            var id = EventHotKeyID()
            guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                                 nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  HotKey.all.indices.contains(Int(id.id)) else { return OSStatus(eventNotHandledErr) }
            Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().onAction(HotKey.all[Int(id.id)].action)
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (index, key) in HotKey.all.enumerated() {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x54_42_54_50, id: UInt32(index))
            let status = RegisterEventHotKey(UInt32(key.keyCode), UInt32(key.modifiers), id, GetApplicationEventTarget(), 0, &reference)
            if status == noErr, let reference { references.append(reference) } else { failed.append(key.label) }
        }
    }

    deinit {
        references.forEach { UnregisterEventHotKey($0) }
        if let handler { RemoveEventHandler(handler) }
    }
}
