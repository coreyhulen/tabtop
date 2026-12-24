// SPDX-License-Identifier: MIT

import Foundation

public enum AppNames {
    public typealias App = (bundleID: String, name: String)

    public static func find(_ wanted: String, known: [App], installed: () -> [App]) -> [String] {
        func matches(_ apps: [App]) -> [String] {
            func same(_ text: String) -> Bool { text.caseInsensitiveCompare(wanted) == .orderedSame }
            if let exact = apps.first(where: { same($0.bundleID) }) { return [exact.bundleID] }
            let named = apps.filter { same($0.name) || same($0.name.replacingOccurrences(of: "Google ", with: "").replacingOccurrences(of: "Microsoft ", with: "")) }
            return Set(named.map(\.bundleID)).sorted()
        }
        let found = matches(known)
        return found.isEmpty ? matches(installed()) : found
    }
}
