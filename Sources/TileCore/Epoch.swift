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

    public func advance() {
        lock.lock()
        defer { lock.unlock() }
        number += 1
    }
}
