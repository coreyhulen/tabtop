// SPDX-License-Identifier: MIT

import Foundation

public enum WebPages {
    public static let app = "com.google.Chrome"
    static let most = 20
    static let longestAddress = 1000

    public static func words(in text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    static func checked(_ typed: [String]) throws -> [String] {
        let found = typed.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard found.count <= most else { throw ActionError.refused("A window can open up to \(most) web pages.") }
        return try found.map(checked)
    }

    private static func checked(_ typed: String) throws -> String {
        let shown = typed.count > 80 ? typed.prefix(79) + "…" : typed
        let problem = ActionError.refused("“\(shown)” is not a web address. Write it like https://example.com.")
        guard typed.count <= longestAddress, !typed.hasPrefix("-"), !typed.contains(where: \.isWhitespace),
              !typed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { throw problem }
        let namesAScheme = typed.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:(?![0-9])", options: .regularExpression) != nil
        guard let url = URL(string: namesAScheme ? typed : "https://" + typed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty else { throw problem }
        return url.absoluteString
    }

    public static func launchArguments(_ pages: [String]) -> [String] {
        guard let pages = try? checked(pages), !pages.isEmpty else { return [] }
        return ["--new-window"] + pages
    }
}

public struct ExtraLaunches {
    public private(set) var isWaiting = false
    private var known: Set<Int32> = []

    public init() {}

    public mutating func started() { isWaiting = true }
    public mutating func launched(_ pid: Int32?) { if let pid { known.insert(pid) } }
    public mutating func finished() { isWaiting = false }

    public func isExtra(_ pid: Int32) -> Bool { isWaiting || known.contains(pid) }
}

extension Desk {
    public func pagesToLaunch(_ bundleID: String) -> [String] { workspaces.slots(for: bundleID).first?.pages ?? [] }

    public func pagesOfNextWindow(of bundleID: String) -> [String] { workspaces.slots(for: bundleID).first { $0.window == nil }?.pages ?? [] }

    var pages: [AppRule: [String]] {
        Dictionary(uniqueKeysWithValues: workspaces.rules.filter { !$0.pages.isEmpty }.map { ($0.rule, $0.pages) })
    }
}
