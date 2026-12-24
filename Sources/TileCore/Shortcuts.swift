// SPDX-License-Identifier: MIT

import Carbon.HIToolbox

public enum ShortcutAction: Hashable, CaseIterable {
    case goTo(Int), last, next, previous, newTab, closeTab, reopen, moveRight, moveLeft, send(Int)
    case maximize, fillScreen, float, nextLayout, evenOut, editLayout, focus(Side), swap(Side), desktop

    public static let numbers = 1...9
    public static let positions = 1...8

    public static let allCases: [ShortcutAction] = numbers.map { .goTo($0) }
        + [.last, .next, .previous, .newTab, .closeTab, .reopen, .moveRight, .moveLeft, .desktop]
        + positions.map { .send($0) }
        + [.maximize, .fillScreen, .float, .nextLayout, .evenOut, .editLayout] + Side.allCases.map { .focus($0) } + Side.allCases.map { .swap($0) }

    public var id: String {
        switch self {
        case .goTo(let position): return "goTo\(position)"
        case .send(let position): return "send\(position)"
        case .focus(let side): return "focus.\(side.rawValue)"
        case .swap(let side): return "swap.\(side.rawValue)"
        default: return "\(self)"
        }
    }

    public var title: String {
        switch self {
        case .goTo(let number): return "Go to group \(number), or to tab \(number) after a group"
        case .last: return "Go to Other, or the last tab"
        case .next: return "Next tab"
        case .previous: return "Previous tab"
        case .newTab: return "New tab"
        case .closeTab: return "Close tab"
        case .reopen: return "Reopen closed tab"
        case .moveRight: return "Move tab right"
        case .moveLeft: return "Move tab left"
        case .send(let position): return "Send window to tab \(position)"
        case .maximize: return "Maximize window in tab"
        case .fillScreen: return "Fill screen with window"
        case .float: return "Float window"
        case .nextLayout: return "Next layout"
        case .evenOut: return "Even out sizes"
        case .editLayout: return "Edit layout"
        case .focus(let side): return "Focus window \(side.direction)"
        case .swap(let side): return "Swap with window \(side.direction)"
        case .desktop: return "Show desktop"
        }
    }

    public init?(id: String) {
        guard let action = Self.allCases.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) else { return nil }
        self = action
    }

    var standard: Shortcut? {
        func digit(_ position: Int) -> Int { Shortcut.digits[position - 1] }
        switch self {
        case .goTo(let number): return Shortcut(digit(number), .option)
        case .send(let position): return Shortcut(digit(position), [.controlCommand, .option])
        case .last: return Shortcut(kVK_ANSI_9, .controlCommand)
        case .next: return Shortcut(kVK_RightArrow, [.controlCommand, .option])
        case .previous: return Shortcut(kVK_LeftArrow, [.controlCommand, .option])
        case .newTab: return Shortcut(kVK_ANSI_T, .controlCommand)
        case .closeTab: return Shortcut(kVK_ANSI_W, .controlCommand)
        case .reopen: return Shortcut(kVK_ANSI_T, [.controlCommand, .shift])
        case .moveRight: return Shortcut(kVK_PageDown, [.controlCommand, .shift])
        case .moveLeft: return Shortcut(kVK_PageUp, [.controlCommand, .shift])
        case .maximize: return Shortcut(kVK_Return, .controlCommand)
        case .fillScreen: return Shortcut(kVK_Return, [.controlCommand, .shift])
        case .float: return Shortcut(kVK_ANSI_P, .controlCommand)
        case .nextLayout: return Shortcut(kVK_ANSI_L, .controlCommand)
        case .evenOut: return Shortcut(kVK_ANSI_E, .controlCommand)
        case .editLayout: return nil
        case .focus(let side): return Shortcut(side.arrow, .controlCommand)
        case .swap(let side): return Shortcut(side.arrow, [.controlCommand, .shift])
        case .desktop: return Shortcut(kVK_ANSI_D, [.controlCommand, .option])
        }
    }
}

private extension Side {
    var arrow: Int {
        switch self {
        case .left: return kVK_LeftArrow
        case .right: return kVK_RightArrow
        case .up: return kVK_UpArrow
        case .down: return kVK_DownArrow
        }
    }

    var direction: String {
        switch self {
        case .left: return "to the left"
        case .right: return "to the right"
        case .up: return "above"
        case .down: return "below"
        }
    }
}

public struct Shortcut: Codable, Hashable {
    public struct Modifiers: OptionSet, Codable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let command = Modifiers(rawValue: cmdKey)
        public static let shift = Modifiers(rawValue: shiftKey)
        public static let option = Modifiers(rawValue: optionKey)
        public static let control = Modifiers(rawValue: controlKey)
        public static let controlCommand: Modifiers = [.control, .command]
    }

    public let keyCode: Int
    public let modifiers: Modifiers

    public init(_ keyCode: Int, _ modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private static let names: [Int: String] = {
        var names = [
            kVK_Return: "Return", kVK_Tab: "Tab", kVK_Space: "Space", kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete",
            kVK_Escape: "Esc", kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_ANSI_KeypadEnter: "Enter",
            kVK_ANSI_0: "0", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
            kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
            kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G",
            kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N",
            kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U",
            kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        ]
        for (index, code) in digits.enumerated() { names[code] = "\(index + 1)" }
        for (index, code) in functionKeys.enumerated() { names[code] = "F\(index + 1)" }
        return names
    }()

    public var label: String { keys.joined() }

    public var keys: [String] {
        let symbols: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1) + [Self.names[keyCode] ?? "Key \(keyCode)"]
    }

    private static let words: [Int: String] = {
        let special = [
            kVK_LeftArrow: "left", kVK_RightArrow: "right", kVK_UpArrow: "up", kVK_DownArrow: "down", kVK_PageUp: "pageup",
            kVK_PageDown: "pagedown", kVK_ForwardDelete: "forwarddelete", kVK_ANSI_Minus: "minus", kVK_ANSI_Equal: "equal",
        ]
        return names.mapValues { $0.lowercased() }.merging(special) { $1 }
    }()

    public var text: String {
        let parts: [(Modifiers, String)] = [(.control, "ctrl"), (.option, "opt"), (.shift, "shift"), (.command, "cmd")]
        return (parts.filter { modifiers.contains($0.0) }.map(\.1) + [Self.words[keyCode] ?? "key\(keyCode)"]).joined(separator: "+")
    }

    public init?(text: String) {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let known: [String: Modifiers] = ["ctrl": .control, "control": .control, "opt": .option, "option": .option, "alt": .option,
                                          "shift": .shift, "cmd": .command, "command": .command]
        var modifiers = Modifiers()
        for part in parts.dropLast() {
            guard let modifier = known[part] else { return nil }
            modifiers.insert(modifier)
        }
        guard let last = parts.last, !last.isEmpty else { return nil }
        let code = Self.words.first { $0.value == last }?.key ?? (last.hasPrefix("key") ? Int(last.dropFirst(3)) : nil)
        guard let code, (0...127).contains(code) else { return nil }
        self.init(code, modifiers)
    }

    public var isSafe: Bool {
        if Self.functionKeys.contains(keyCode) || modifiers == .option && Self.digits.contains(keyCode) { return true }
        let held = [Modifiers.command, .control, .option, .shift].filter(modifiers.contains).count
        return held >= 2 && (modifiers.contains(.command) || modifiers.contains(.control))
    }
}

public struct Shortcuts: Codable, Equatable {
    public enum Problem: Error, Equatable {
        case tooPlain, used(by: ShortcutAction), usedByMacOS, refused

        public func explained(_ shortcut: Shortcut) -> String {
            switch self {
            case .tooPlain: return "\(shortcut.label) would block normal typing. Use at least two of ⌃ ⌥ ⇧ ⌘, including ⌃ or ⌘, or use ⌥ with a number from 1 to 9."
            case .used(let action): return "\(shortcut.label) is already used for “\(action.title)”. Clear that one first."
            case .usedByMacOS: return "macOS already uses \(shortcut.label). Nothing was changed."
            case .refused: return "macOS did not accept \(shortcut.label). Nothing was changed."
            }
        }
    }

    private var changed: [String: Shortcut] = [:]
    private var cleared: Set<String> = []

    public init() {}

    public subscript(_ action: ShortcutAction) -> Shortcut? {
        cleared.contains(action.id) ? nil : changed[action.id] ?? action.standard
    }

    public var all: [(action: ShortcutAction, shortcut: Shortcut)] {
        ShortcutAction.allCases.compactMap { action in self[action].map { (action, $0) } }
    }

    public var areStandard: Bool { changed.isEmpty && cleared.isEmpty }

    public func problem(with shortcut: Shortcut, for action: ShortcutAction) -> Problem? {
        if !shortcut.isSafe { return .tooPlain }
        return all.first { $0.shortcut == shortcut && $0.action != action }.map { .used(by: $0.action) }
    }

    public mutating func set(_ shortcut: Shortcut, for action: ShortcutAction) throws {
        if let problem = problem(with: shortcut, for: action) { throw problem }
        cleared.remove(action.id)
        changed[action.id] = shortcut == action.standard ? nil : shortcut
    }

    public mutating func clear(_ action: ShortcutAction) {
        changed[action.id] = nil
        if action.standard != nil { cleared.insert(action.id) }
    }
}
