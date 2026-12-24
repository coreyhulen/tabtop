// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class TabLayoutTests: XCTestCase {
    let area = CGRect(x: 0, y: 50, width: 2560, height: 1390)

    private func layout(_ kind: LayoutKind, _ count: WindowID) -> TabLayout {
        var layout = TabLayout(kind: kind)
        for last in 0...count { sync(&layout, Array(1..<(last + 1))) }
        return layout
    }

    private func sync(_ layout: inout TabLayout, _ present: [WindowID], belongs: Set<WindowID>? = nil) {
        layout.sync(present: present.filter { !layout.floating.contains($0) }, pending: [], belongs: { (belongs ?? Set(present)).contains($0) })
    }

    private func frames(_ layout: TabLayout, setup: String = "s", minimum: [WindowID: CGSize] = [:],
                        absent: Set<WindowID> = []) -> [WindowID: CGRect] {
        layout.frames(in: area, setup: setup, present: { !absent.contains($0) }, minimum: { minimum[$0] ?? .zero })
    }

    private func widths(_ frames: [WindowID: CGRect]) -> [CGFloat] {
        var seen: [CGFloat: CGFloat] = [:]
        for frame in frames.values { seen[frame.minX] = frame.width }
        return seen.sorted { $0.key < $1.key }.map(\.value)
    }

    func testEvenColumnsFromOneToEightWindows() {
        let expected: [[CGFloat]] = [[2560], [1280, 1280], [853, 854, 853]] + Array(repeating: [640, 640, 640, 640], count: 5)
        for count in 1...8 {
            let layout = layout(.even, WindowID(count))
            XCTAssertEqual(widths(frames(layout)), expected[count - 1], "\(count)")
            XCTAssertEqual(frames(layout).count, min(count, 4))
            XCTAssertTrue(frames(layout).values.allSatisfy { $0.height == area.height })
        }
        XCTAssertEqual(layout(.even, 6).slots, [[1], [2], [3], [4]])
        XCTAssertEqual(layout(.even, 6).floating, [5, 6])
    }

    func testWidePlusTwoFromOneToEightWindows() {
        let expected: [[CGFloat]] = [[1280], [1280, 640]] + Array(repeating: [1280, 640, 640], count: 6)
        for count in 1...8 {
            XCTAssertEqual(widths(frames(layout(.widePlusTwo, WindowID(count)))), expected[count - 1], "\(count)")
        }
    }

    func testGridFromOneToEightWindows() {
        for count in 1...8 {
            let frames = frames(layout(.grid, WindowID(count)))
            XCTAssertEqual(frames.count, min(count, 4))
            let distinct = Set(frames.values.map { "\($0)" })
            XCTAssertEqual(distinct.count, min(count, 4))
            let covered = Dictionary(grouping: frames.values) { "\($0)" }.values.reduce(0) { $0 + $1[0].width * $1[0].height }
            XCTAssertEqual(covered, area.width * area.height * CGFloat(min(count, 4)) / 4)
        }
        let four = frames(layout(.grid, 4))
        XCTAssertEqual(four[2]?.origin, CGPoint(x: 1280, y: 50))
        XCTAssertEqual(four[3]?.origin, CGPoint(x: 0, y: 745))
    }

    func testSplitLayoutsFromOneToEightWindows() {
        let full = Array(repeating: [CGFloat(853), 854, 853], count: 5)
        for (kind, expected) in [(LayoutKind.splitRight, [[853], [853, 854], [853, 854, 853]] + full), (.splitLeft, [[853], [853], [853, 854]] + full)] {
            for count in 1...8 {
                let frames = frames(layout(kind, WindowID(count)))
                XCTAssertEqual(widths(frames), expected[count - 1], "\(kind) \(count)")
                XCTAssertEqual(Set(frames.values.map { "\($0)" }).count, min(count, 4))
                XCTAssertEqual(frames.values.filter { $0.height < area.height }.count, kind == .splitLeft ? min(count, 2) : max(min(count, 4) - 2, 0))
            }
        }
    }

    func testResizingTheSplitColumnChangesOnlyItsOwnHeights() {
        for (kind, upper, lower) in [(LayoutKind.splitRight, WindowID(3), WindowID(4)), (.splitLeft, 1, 2)] {
            var layout = layout(kind, 4)
            let before = frames(layout)
            layout.resize(upper, from: before[upper]!, edges: [.down: 100], in: area, setup: "s", present: { _ in true }, minimum: { _ in .zero })
            let after = frames(layout)
            XCTAssertEqual(after[upper]!.height, 795, accuracy: 1)
            XCTAssertEqual(after[lower]!.height, 595, accuracy: 1)
            for id in before.keys where id != upper && id != lower { XCTAssertEqual(after[id], before[id]) }
        }
    }

    func testFreePlacesNothing() {
        XCTAssertTrue(frames(layout(.free, 5)).isEmpty)
    }

    func testGapsAppearBetweenWindowsAndAroundTheOutside() {
        for gap in TabLayout.gaps {
            var layout = layout(.even, 4)
            layout.gap = gap
            let sorted = frames(layout).values.sorted { $0.minX < $1.minX }
            XCTAssertEqual(sorted.first?.minX, area.minX + gap)
            XCTAssertTrue(sorted.allSatisfy { $0.minY == area.minY + gap && $0.maxY == area.maxY - gap })
            XCTAssertEqual(sorted.last?.maxX, area.maxX - gap)
            for (a, b) in zip(sorted, sorted.dropFirst()) { XCTAssertEqual(b.minX - a.maxX, gap) }
        }
    }

    func testMinimumSizeTakesWhatItNeedsAndTheRestShare() {
        let sizes = frames(layout(.even, 4), minimum: [2: CGSize(width: 1000, height: 0)])
        XCTAssertEqual(sizes[2]?.width, 1000)
        XCTAssertEqual(sizes[1]?.width, 520)
        XCTAssertEqual(sizes.values.map(\.width).reduce(0, +), 2560)
    }

    func testImpossibleMinimumsStillFillTheArea() {
        let need = CGSize(width: 1500, height: 2000)
        let sizes = frames(layout(.even, 2), minimum: [1: need, 2: need])
        XCTAssertEqual(sizes[1]?.width, 1280)
        XCTAssertEqual(sizes[2]?.maxX, area.maxX)
        XCTAssertEqual(sizes[1]?.height, area.height)
    }

    func testResizingOneBorderMovesOnlyTheNeighbor() {
        var layout = layout(.even, 4)
        let before = frames(layout)
        layout.resize(2, from: before[2]!, edges: [.right: 200], in: area, setup: "s", present: { _ in true }, minimum: { _ in .zero })
        let after = frames(layout)
        XCTAssertEqual(after[1], before[1])
        XCTAssertEqual(after[4], before[4])
        XCTAssertEqual(after[2]!.width, 840, accuracy: 1)
        XCTAssertEqual(after[3]!.width, 440, accuracy: 1)
        XCTAssertEqual(frames(layout, setup: "other"), before)
        layout.evenOut(setup: "s")
        XCTAssertEqual(frames(layout), before)
    }

    func testResizingKeepsASmallestWidth() {
        var layout = layout(.even, 2)
        layout.resize(1, from: frames(layout)[1]!, edges: [.right: 5000], in: area, setup: "s", present: { _ in true }, minimum: { _ in .zero })
        XCTAssertEqual(frames(layout)[2]!.width, TabLayout.smallest.width, accuracy: 1)
    }

    func testResizingRowsInAGrid() {
        var layout = layout(.grid, 4)
        let before = frames(layout)
        layout.resize(1, from: before[1]!, edges: [.down: 100], in: area, setup: "s", present: { _ in true }, minimum: { _ in .zero })
        let after = frames(layout)
        XCTAssertEqual(after[1]!.height, 795, accuracy: 1)
        XCTAssertEqual(after[3]!.height, 595, accuracy: 1)
        XCTAssertEqual(after[2], before[2])
    }

    func testClosingAColumnUnstacksAWindow() {
        var layout = layout(.even, 5)
        layout.order([[1], [2], [3], [4, 5]])
        sync(&layout, [1, 3, 4, 5])
        XCTAssertEqual(layout.slots, [[1], [3], [4], [5]])
    }

    func testAStackMadeOnPurposeComesBackTogether() {
        var layout = layout(.halves, 3)
        layout.order([[1], [2, 3]])
        sync(&layout, [1, 2], belongs: [1, 2, 3])
        XCTAssertEqual(layout.slots, [[1], [2]])
        sync(&layout, [1, 2, 3])
        XCTAssertEqual(layout.slots, [[1], [2, 3]])
        XCTAssertEqual(layout.floating, [])
        XCTAssertNil(layout.stacked)
    }

    func testAWindowReturnsToItsOldSlot() {
        var layout = layout(.even, 3)
        sync(&layout, [1, 3], belongs: [1, 2, 3])
        XCTAssertEqual(widths(frames(layout)), [1280, 1280])
        sync(&layout, [1, 2, 3])
        XCTAssertEqual(layout.slots, [[1], [2], [3]])
    }

    func testAWindowThatLeftTheTabHasNoSeat() {
        var layout = layout(.even, 3)
        sync(&layout, [2, 3])
        sync(&layout, [1, 2, 3])
        XCTAssertEqual(layout.slots, [[2], [3], [1]])
    }

    func testChangingLayoutKeepsEveryWindowAndNeverStacks() {
        for kind in LayoutKind.allCases where kind != .free {
            for next in LayoutKind.allCases where next != .free {
                var layout = layout(kind, 7)
                layout.setKind(next)
                sync(&layout, Array(1...7))
                XCTAssertEqual(layout.slots.map(\.count), Array(repeating: 1, count: next.capacity))
                XCTAssertEqual(Set(layout.slots.joined()).union(layout.floating), Set(1...7))
                XCTAssertTrue(layout.floating.isDisjoint(with: layout.slots.joined()))
            }
        }
    }

    func testALargerLayoutTakesBackTheWindowsThatHadNoRoomInTheirOldOrder() {
        var layout = layout(.even, 4)
        layout.setKind(.halves)
        XCTAssertEqual(layout.slots, [[1], [2]])
        XCTAssertEqual(layout.floating, [3, 4])
        sync(&layout, [1, 2, 3, 4])
        layout.setKind(.grid)
        sync(&layout, [4, 3, 2, 1])
        XCTAssertEqual(layout.slots, [[1], [2], [3], [4]])
        XCTAssertEqual(layout.floating, [])
        XCTAssertNil(layout.crowdedOut)
    }

    func testWindowsStayInTheirAreaWhenOthersComeAndGo() {
        for kind in LayoutKind.allCases where kind.keepsAreas {
            var layout = layout(kind, WindowID(kind.capacity))
            let full = frames(layout)
            for gone in 1...WindowID(kind.capacity) {
                let rest = full.keys.filter { $0 != gone }.sorted()
                sync(&layout, rest)
                XCTAssertEqual(frames(layout), full.filter { $0.key != gone }, "\(kind) without \(gone)")
                sync(&layout, rest + [gone])
                XCTAssertEqual(frames(layout), full, "\(kind) with \(gone) again")
            }
        }
    }

    func testLayoutsSavedWithoutEmptyAreasGetThem() {
        var layout = TabLayout(kind: .thirds)
        layout.slots = [[1], [2]]
        layout.sync(present: [1, 2], pending: [], belongs: { _ in true }, areas: [2: 3])
        XCTAssertEqual(layout.slots, [[1], [], [2]])
    }

    func testNewWindowsLeaveAreasAloneThatWaitForAnApp() {
        var layout = TabLayout(kind: .thirds)
        for id in 1...3 as ClosedRange<WindowID> { layout.sync(present: Array(1...id), pending: [], belongs: { _ in true }, awaited: { [1] }) }
        XCTAssertEqual(layout.slots, [[3], [1], [2]])
    }

    func testChangingBetweenLayoutsKeepsEmptyAreas() {
        var layout = TabLayout(kind: .thirds)
        layout.order([[], [1], [2]])
        layout.setKind(.widePlusTwo)
        XCTAssertEqual(layout.slots, [[], [1], [2]])
        layout.setKind(.halves)
        XCTAssertEqual(layout.slots, [[2], [1]])
        layout.setKind(.even)
        XCTAssertEqual(layout.slots, [[2], [1]])
    }

    func testLayoutsCycle() {
        XCTAssertEqual(LayoutKind.even.next, .widePlusTwo)
        XCTAssertEqual(LayoutKind.widePlusTwo.next, .grid)
        XCTAssertEqual(LayoutKind.grid.next, .free)
        XCTAssertEqual(LayoutKind.free.next, .even)
    }
}
