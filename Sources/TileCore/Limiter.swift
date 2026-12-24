// SPDX-License-Identifier: MIT

import Foundation

public struct Limiter<Key: Hashable> {
    private let limit: Int
    private let period: TimeInterval
    private var uses: [Key: [TimeInterval]] = [:]

    public init(limit: Int, period: TimeInterval) {
        self.limit = limit
        self.period = period
    }

    public mutating func allow(_ key: Key, now: TimeInterval) -> Bool {
        let recent = (uses[key] ?? []).filter { now - $0 < period }
        guard recent.count < limit else {
            uses[key] = recent
            return false
        }
        uses[key] = recent + [now]
        return true
    }

    public mutating func reset() { uses = [:] }
}
