// SPDX-License-Identifier: MIT

import Foundation

public struct ReleaseVersion: Comparable, Equatable {
    enum Label: Comparable {
        case number(Int), word(String)

        init?(_ text: Substring) {
            if text.allSatisfy({ ("0"..."9").contains($0) }), let number = Int(text) {
                self = .number(number)
            } else if !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                self = .word(String(text))
            } else {
                return nil
            }
        }

        var text: String {
            switch self {
            case .number(let number): return String(number)
            case .word(let word): return word
            }
        }
    }

    public let numbers: [Int]
    let labels: [Label]

    public init?(_ text: String) {
        let halves = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let parts = halves[0].split(separator: ".", omittingEmptySubsequences: false)
        let found = parts.compactMap { part in part.allSatisfy { ("0"..."9").contains($0) } ? Int(part) : nil }
        let suffix = halves.count == 2 ? halves[1].split(separator: ".", omittingEmptySubsequences: false) : []
        let labels = suffix.compactMap(Label.init)
        guard (1...4).contains(parts.count), found.count == parts.count, labels.count == suffix.count else { return nil }
        numbers = found
        self.labels = labels
    }

    public var isPrerelease: Bool { !labels.isEmpty }
    public var text: String { numbers.map(String.init).joined(separator: ".") + (isPrerelease ? "-" + labels.map(\.text).joined(separator: ".") : "") }

    private var padded: [Int] { numbers + Array(repeating: 0, count: 4 - numbers.count) }
    public static func == (a: Self, b: Self) -> Bool { a.padded == b.padded && a.labels == b.labels }
    public static func < (a: Self, b: Self) -> Bool {
        if a.padded != b.padded { return a.padded.lexicographicallyPrecedes(b.padded) }
        if a.isPrerelease != b.isPrerelease { return a.isPrerelease }
        return a.labels.lexicographicallyPrecedes(b.labels)
    }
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
