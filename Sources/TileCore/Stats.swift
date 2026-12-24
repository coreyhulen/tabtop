// SPDX-License-Identifier: MIT

public struct Stats: Equatable {
    public let count: Int
    public let median: Double
    public let p95: Double
    public let max: Double

    public init?(_ samples: [Double]) {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        func rank(_ p: Double) -> Double {
            let i = Int((p * Double(sorted.count)).rounded(.up)) - 1
            return sorted[Swift.min(Swift.max(i, 0), sorted.count - 1)]
        }
        count = sorted.count
        median = rank(0.5)
        p95 = rank(0.95)
        max = sorted[sorted.count - 1]
    }
}
