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

    public static let gray = TabColor(name: "gray")
    public static let blue = TabColor(name: "blue")
    public static let red = TabColor(name: "red")
    public static let yellow = TabColor(name: "yellow")
    public static let green = TabColor(name: "green")
    public static let pink = TabColor(name: "pink")
    public static let purple = TabColor(name: "purple")
    public static let cyan = TabColor(name: "cyan")
    public static let allCases = [gray, blue, red, yellow, green, pink, purple, cyan]

    private init(name: String) { self.name = name }
    public init(custom: RGB) { name = custom.hex }

    public var custom: RGB? { RGB(hex: name) }

    public init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        self = RGB(hex: name).map(TabColor.init(custom:)) ?? Self.allCases.first { $0.name == name } ?? .gray
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}
