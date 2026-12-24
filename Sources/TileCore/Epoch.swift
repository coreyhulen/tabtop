// SPDX-License-Identifier: MIT

import Foundation

public final class Epoch {
    private let lock = NSLock()
    private var number = 0

    public init() {}

    public var current: Int {
        lock.lock()
        defer { lock.unlock() }
        return number
    }

    @discardableResult
    public func advance() -> Int {
        lock.lock()
        defer { lock.unlock() }
        number += 1
        return number
    }
}
