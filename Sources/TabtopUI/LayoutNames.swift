// SPDX-License-Identifier: MIT

import CoreGraphics
import TileCore

extension LayoutKind {
    var title: String {
        switch self {
        case .even: return "Even Columns"
        case .halves: return "50 / 50"
        case .narrowWide: return "33 / 67"
        case .wideNarrow: return "67 / 33"
        case .thirds: return "33 / 33 / 33"
        case .widePlusTwo: return "50 / 25 / 25"
        case .wideMiddle: return "25 / 50 / 25"
        case .wideRight: return "25 / 25 / 50"
        case .grid: return "Grid"
        case .largeLeft: return "Large Left"
        case .largeRight: return "Large Right"
        case .rows: return "Two Rows"
        case .free: return "Free"
        }
    }

    var caption: String { self == .even ? "Even" : title.replacingOccurrences(of: " / ", with: "/") }

    var explanation: String {
        switch self {
        case .even: return "Up to four equal columns"
        case .halves, .narrowWide, .wideNarrow: return "Two columns"
        case .thirds, .widePlusTwo, .wideMiddle, .wideRight: return "Three columns"
        case .grid: return "Two by two"
        case .largeLeft: return "One large on the left, two stacked on the right"
        case .largeRight: return "One large on the right, two stacked on the left"
        case .rows: return "One above the other"
        case .free: return "Windows stay where you put them"
        }
    }

    static func gapName(_ gap: CGFloat) -> String { gap == 0 ? "None" : "\(Int(gap)) points" }
}
