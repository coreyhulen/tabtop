// SPDX-License-Identifier: MIT

import AppKit
import CoreText

struct IconChoice: Identifiable, Equatable {
    let icon: String
    let words: String
    var id: String { icon }
}

struct IconCatalog {
    var symbols: [IconChoice] = []
    var emoji: [IconChoice] = []

    static let common: [(name: String, symbol: String)] = [
        ("Star", "star.fill"), ("Home", "house.fill"), ("Work", "briefcase.fill"), ("Code", "chevron.left.forwardslash.chevron.right"),
        ("Terminal", "terminal.fill"), ("Chat", "bubble.left.and.bubble.right.fill"), ("Mail", "envelope.fill"),
        ("Calendar", "calendar"), ("Web", "globe"), ("Notes", "note.text"), ("Book", "book.fill"), ("Music", "music.note"),
        ("Photos", "photo.fill"), ("Video", "play.rectangle.fill"), ("Games", "gamecontroller.fill"), ("Money", "dollarsign.circle.fill"),
        ("Build", "hammer.fill"), ("3D", "cube.fill"), ("Idea", "lightbulb.fill"), ("Heart", "heart.fill"),
    ]

    static let systemFolder = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources")

    static func load(from folder: URL = systemFolder) -> IconCatalog { IconCatalog(symbols: findSymbols(in: folder), emoji: findEmoji()) }

    static func isEmoji(_ icon: String) -> Bool { !icon.isEmpty && !icon.allSatisfy(\.isASCII) }

    static func exists(_ icon: String) -> Bool { isEmoji(icon) || NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil }

    static func isUsable(_ icon: String) -> Bool { isEmoji(icon) ? typedEmoji(icon)?.icon == icon : exists(icon) }

    private static func findSymbols(in folder: URL) -> [IconChoice] {
        func read(_ file: String) -> Any? {
            (try? Data(contentsOf: folder.appendingPathComponent(file))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
        }
        guard let names = read("symbol_order.plist") as? [String], !names.isEmpty else {
            return commonChoices
        }
        let words = read("symbol_search.plist") as? [String: [String]] ?? [:]
        let restricted = read("symbol_restrictions.strings") as? [String: String] ?? [:]
        let all = Set(names)
        return commonChoices.filter { !all.contains($0.icon) } + names.filter { name in
            guard restricted[name] == nil else { return false }
            let parts = name.split(separator: ".")
            let isForOneLanguage = parts.last!.count <= 3 && parts.last!.allSatisfy(\.isLetter)
                && Locale.LanguageCode(String(parts.last!)).isISOLanguage && all.contains(parts.dropLast().joined(separator: "."))
            return !isForOneLanguage && parts.last != "rtl"
        }.map { IconChoice(icon: $0, words: ([spaced($0)] + (words[$0] ?? [])).joined(separator: " ").lowercased()) }
    }

    private static let commonChoices = common.map { IconChoice(icon: $0.symbol, words: spaced($0.symbol) + " " + $0.name.lowercased()) }

    private static func spaced(_ name: String) -> String { name.replacingOccurrences(of: ".", with: " ") }

    private static func findEmoji() -> [IconChoice] {
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 12, nil)
        let ranges: [ClosedRange<UInt32>] = [0x1F300...0x1FAFF, 0x2300...0x23FF, 0x2600...0x27BF, 0x2B00...0x2BFF]
        return ranges.flatMap { $0 }.compactMap(Unicode.Scalar.init).compactMap { scalar in
            let facts = scalar.properties
            guard facts.isEmoji, !facts.isEmojiModifier, let name = facts.name else { return nil }
            let letters = Array(String(scalar).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: letters.count)
            guard CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count) else { return nil }
            return IconChoice(icon: String(scalar) + (facts.isEmojiPresentation ? "" : "\u{FE0F}"), words: name.lowercased())
        }
    }

    static func typedEmoji(_ text: String) -> IconChoice? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count == 1, let scalars = text.first?.unicodeScalars, scalars.contains(where: { $0.properties.isEmoji && !$0.isASCII }) else { return nil }
        return IconChoice(icon: text, words: text)
    }

    static func matching(_ text: String, in choices: [IconChoice]) -> [IconChoice] {
        let wanted = text.lowercased().split(whereSeparator: { $0 == " " || $0 == "." }).map(String.init)
        guard let first = wanted.first else { return choices }
        let found = choices.filter { choice in wanted.allSatisfy(choice.words.contains) }
        let exact = wanted.joined(separator: " ")
        func rank(_ choice: IconChoice) -> Int { spaced(choice.icon) == exact || choice.words == exact ? 0 : choice.words.hasPrefix(first) ? 1 : 2 }
        return (0...2).flatMap { place in found.filter { rank($0) == place } }
    }
}
