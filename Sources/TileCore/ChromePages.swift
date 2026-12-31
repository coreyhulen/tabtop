// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public struct ChromeWindow: Codable, Equatable {
    public static let blankPages: Set<String> = ["", "about:blank", "chrome://newtab/", "chrome://new-tab-page/"]

    public let id: String
    let title: String
    let x, y, width, height: Double
    let pages: [String]
    let active: Int
    let isPrivate: Bool

    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    public var isBlank: Bool { !isPrivate && pages.allSatisfy(Self.blankPages.contains) }
}

public struct NumberedWindow: Equatable {
    let number: Int
    let title: String?
    let frame: CGRect
}

public struct ChromePages: Codable, Equatable {
    public struct Pages: Codable, Equatable {
        static let limit = 100
        public let addresses: [String]
        public let active: Int

        init?(_ window: ChromeWindow) {
            guard !window.isPrivate else { return nil }
            let kept = window.pages.enumerated().filter { ["http", "https"].contains(URL(string: $0.element)?.scheme?.lowercased()) }.prefix(Self.limit)
            guard !kept.isEmpty else { return nil }
            addresses = kept.map(\.element)
            active = min(kept.filter { $0.offset < window.active }.count, kept.count - 1)
        }
    }

    public private(set) var windows: [Int: Pages] = [:]

    public init() {}

    public mutating func remember(_ found: [Int: ChromeWindow], numbers: Set<Int>) {
        windows = windows.filter { numbers.contains($0.key) }
        for (number, window) in found { if let pages = Pages(window) { windows[number] = pages } }
    }

    public static func match(_ numbered: [NumberedWindow], to windows: [ChromeWindow]) -> [Int: ChromeWindow] {
        let likeness = numbered.map { mine in
            windows.map { other in
                (!other.title.isEmpty && mine.title?.hasPrefix(other.title) == true ? 2 : 0) + (Fit.close(mine.frame, other.frame) ? 1 : 0)
            }
        }
        var found: [Int: ChromeWindow] = [:]
        for (row, mine) in numbered.enumerated() {
            guard let best = likeness[row].max(), best > 0, likeness[row].filter({ $0 == best }).count == 1 else { continue }
            let column = likeness[row].firstIndex(of: best)!
            if likeness.indices.allSatisfy({ $0 == row || likeness[$0][column] < best }) { found[mine.number] = windows[column] }
        }
        return found
    }
}

extension Desk {
    public func numberedWindows(of bundleID: String) -> [NumberedWindow] {
        workspaces.slots(for: bundleID).compactMap { slot in
            slot.window.flatMap { records[$0] }.map { NumberedWindow(number: slot.number, title: $0.info.title, frame: $0.info.frame) }
        }
    }

    public func nextNumber(of bundleID: String) -> Int? { workspaces.slots(for: bundleID).first { $0.window == nil }?.number }
}
