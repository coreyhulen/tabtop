// SPDX-License-Identifier: MIT

import Foundation

public struct WindowRefill {
    public enum Step: Equatable { case wait(TimeInterval), open, done }

    public static let restorePatience: TimeInterval = 5
    static let answerPatience: TimeInterval = 5
    static let pause: TimeInterval = 0.5

    private var left: Int
    private var lastArrival: TimeInterval
    private var asked: (at: TimeInterval, missing: Int)?

    public init(missing: Int, now: TimeInterval) {
        left = missing
        lastArrival = now
    }

    public mutating func windowArrived(now: TimeInterval) { lastArrival = now }

    public mutating func stop() { left = 0 }

    public mutating func next(missing: Int, now: TimeInterval) -> Step {
        left = min(left, missing)
        guard left > 0 else { return .done }
        if let asked {
            if missing > asked.missing || lastArrival <= asked.at && now - asked.at >= Self.answerPatience {
                stop()
                return .done
            }
            if lastArrival <= asked.at { return .wait(asked.at + Self.answerPatience - now) }
        }
        let ready = lastArrival + (asked == nil ? Self.restorePatience : Self.pause)
        guard now >= ready else { return .wait(ready - now) }
        left -= 1
        asked = (now, missing)
        return .open
    }
}
