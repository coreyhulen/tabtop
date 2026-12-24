// SPDX-License-Identifier: MIT

import Foundation

public struct ReleaseVersion: Comparable, Equatable {
    public let numbers: [Int]

    public init?(_ text: String) {
        let parts = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: ".", omittingEmptySubsequences: false)
        let found = parts.compactMap { part in part.allSatisfy { ("0"..."9").contains($0) } ? Int(part) : nil }
        guard (1...4).contains(parts.count), found.count == parts.count else { return nil }
        numbers = found
    }

    public var text: String { numbers.map(String.init).joined(separator: ".") }

    private var padded: [Int] { numbers + Array(repeating: 0, count: 4 - numbers.count) }
    public static func == (a: Self, b: Self) -> Bool { a.padded == b.padded }
    public static func < (a: Self, b: Self) -> Bool { a.padded.lexicographicallyPrecedes(b.padded) }
}

public enum UpdateStatus: Equatable {
    case unknown, checking, current, available(String), installing(String), failed(String)

    private var word: String {
        switch self {
        case .unknown: return "not-checked"
        case .checking: return "checking"
        case .current: return "up-to-date"
        case .available: return "available"
        case .installing: return "installing"
        case .failed: return "failed"
        }
    }

    public var text: String {
        switch self {
        case .unknown: return "Not checked yet."
        case .checking: return "Checking…"
        case .current: return "This is the latest version."
        case .available(let version): return "Tabtop \(version) is available."
        case .installing(let version): return "Installing Tabtop \(version). Tabtop restarts when it is ready."
        case .failed(let problem): return problem
        }
    }

    func json(current: String) -> JSONValue {
        var latest = JSONValue.null
        if case .available(let version) = self { latest = .string(version) }
        if case .installing(let version) = self { latest = .string(version) }
        return .object(["status": .string(word), "version": .string(current), "newVersion": latest, "message": .string(text)])
    }
}
