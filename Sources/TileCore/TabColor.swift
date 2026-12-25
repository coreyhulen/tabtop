// SPDX-License-Identifier: MIT

import Foundation

public struct RGB: Hashable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public static let white = RGB(red: 1, green: 1, blue: 1)
    public static let black = RGB(red: 0, green: 0, blue: 0)

    public init(red: Double, green: Double, blue: Double) {
        func whole(_ value: Double) -> Double { (min(max(value.isFinite ? value : 0, 0), 1) * 255).rounded() / 255 }
        self.red = whole(red)
        self.green = whole(green)
        self.blue = whole(blue)
    }

    public init?(hex: String) {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit), let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    public var hex: String { String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded())) }

    var luminance: Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    public func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    public var textColor: RGB { contrast(with: .white) >= contrast(with: .black) ? .white : .black }

    public func visible(on background: RGB, contrast wanted: Double = 2) -> RGB {
        let end = background.textColor
        for step in 0...20 {
            let share = Double(step) / 20
            let mixed = RGB(red: red + (end.red - red) * share, green: green + (end.green - green) * share, blue: blue + (end.blue - blue) * share)
            if mixed.contrast(with: background) >= wanted { return mixed }
        }
        return end
    }
}

public struct TabColor: Hashable, Codable, CaseIterable {
    public let name: String
    public let rgb: RGB

    public static let olive = TabColor(name: "olive", hex: "#69702F")
    public static let coyote = TabColor(name: "coyote", hex: "#AD8B5C")
    public static let steel = TabColor(name: "steel", hex: "#46698A")
    public static let rust = TabColor(name: "rust", hex: "#9C4431")
    public static let ranger = TabColor(name: "ranger", hex: "#3F6B59")
    public static let sand = TabColor(name: "sand", hex: "#CDBC94")
    public static let dusk = TabColor(name: "dusk", hex: "#6E5C80")
    public static let blaze = TabColor(name: "blaze", hex: "#D26F2E")
    public static let earth = TabColor(name: "earth", hex: "#79583F")
    public static let gunmetal = TabColor(name: "gunmetal", hex: "#5E6973")
    public static let allCases = [olive, coyote, steel, rust, ranger, sand, dusk, blaze, earth, gunmetal]

    private static let replacements = [
        "gray": gunmetal, "blue": steel, "red": rust, "yellow": coyote, "green": olive, "pink": blaze, "purple": dusk, "cyan": ranger,
    ]

    private init(name: String, hex: String) {
        self.name = name
        rgb = RGB(hex: hex)!
    }

    public init(custom: RGB) {
        name = custom.hex
        rgb = custom
    }

    public init?(text: String) {
        let word = text.lowercased()
        guard let color = Self.allCases.first(where: { $0.name == word }) ?? Self.replacements[word] ?? RGB(hex: text).map(TabColor.init(custom:)) else { return nil }
        self = color
    }

    public static let none = "none"

    public static func orNone(text: String) -> TabColor?? { text.lowercased() == none ? .some(nil) : TabColor(text: text).map { .some($0) } }

    public var custom: RGB? { name.hasPrefix("#") ? rgb : nil }

    public init(from decoder: Decoder) throws {
        self = TabColor(text: try decoder.singleValueContainer().decode(String.self)) ?? .gunmetal
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

struct ColorOrNone: Codable, Equatable {
    var color: TabColor?

    init(_ color: TabColor?) { self.color = color }

    init(from decoder: Decoder) throws {
        color = TabColor.orNone(text: try decoder.singleValueContainer().decode(String.self)) ?? .gunmetal
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(color?.name ?? TabColor.none)
    }
}
