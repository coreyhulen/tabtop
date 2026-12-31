// SPDX-License-Identifier: MIT

import CoreGraphics

public enum AppRule: Hashable {
    case all(String)
    case window(String, number: Int)
    case title(String, contains: String)

    public var bundleID: String {
        switch self {
        case .all(let bundleID), .window(let bundleID, _), .title(let bundleID, _): return bundleID
        }
    }

    var key: String {
        switch self {
        case .all(let bundleID): return "all|\(bundleID)"
        case .window(let bundleID, let number): return "window|\(bundleID)|\(number)"
        case .title(let bundleID, let text): return "title|\(bundleID)|\(text)"
        }
    }
}

public struct RuleRow: Equatable, Identifiable {
    public let rule: AppRule
    public let tab: TabID?
    public let floats: Bool
    public let switches: Bool
    public let opensAfterRestart: Bool
    public let area: Int?
    public let pages: [String]
    public var id: AppRule { rule }
}

struct FloatPlace: Codable, Equatable {
    let rule: String
    let tab: TabID
    let setup: String
    var frame: CGRect
}
