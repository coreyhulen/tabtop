// SPDX-License-Identifier: MIT

import Foundation

public struct LayoutHistory {
    private struct Step {
        let before: Desk
        var after: Desk
    }

    static let limit = 100
    private var steps: [Step] = []

    public init() {}

    public mutating func record(from before: Desk, to after: Desk) {
        steps.append(Step(before: before, after: after))
        if steps.count > Self.limit { steps.removeFirst() }
    }

    public func canUndo(on desk: Desk) -> Bool { steps.last?.after.hasSameSetup(as: desk) ?? false }

    public mutating func undo(on desk: Desk) throws -> Desk {
        guard let last = steps.last else { throw ActionError.refused("There is no change in the layout editor to undo.") }
        guard canUndo(on: desk) else { throw ActionError.refused("Something else changed since then, so undoing would lose that too. Nothing was undone.") }
        var old = desk
        old.putBack(last.before, changedTo: last.after)
        steps.removeLast()
        return old
    }
}
