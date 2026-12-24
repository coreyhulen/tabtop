// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class ParkingTests: XCTestCase {
    let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)

    func testSingleDisplayLeavesOnePoint() {
        let origin = Parking.origin(for: window, displays: [main])
        XCTAssertEqual(origin, CGPoint(x: 1511, y: 981))
        XCTAssertEqual(Parking.visibleArea(CGRect(origin: origin, size: window.size), [main]), 1)
    }

    func testAvoidsTallerDisplayOnTheRight() {
        let right = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let origin = Parking.origin(for: window, displays: [main, right])
        XCTAssertEqual(origin, CGPoint(x: -799, y: 981))
    }

    func testParksOnTheDisplayHoldingTheWindow() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let onLeft = CGRect(x: -1800, y: 50, width: 800, height: 600)
        let origin = Parking.origin(for: onLeft, displays: [main, left])
        XCTAssertEqual(origin.y, 1079)
    }

    func testVisibleSizeOfClampedWindow() {
        let clamped = CGRect(x: 1472, y: 950, width: 800, height: 600)
        XCTAssertEqual(Parking.visibleSize(clamped, [main]), CGSize(width: 40, height: 32))
    }

    func testVisibleSizeIsZeroOffScreen() {
        let offScreen = CGRect(x: 5000, y: 5000, width: 800, height: 600)
        XCTAssertEqual(Parking.visibleSize(offScreen, [main]), .zero)
    }

    private func sliver(_ window: CGRect, _ displays: [CGRect]) -> CGFloat {
        var landed = Parking.origin(for: window, displays: displays)
        landed.y += 1 - Parking.tallestSliver
        return Parking.visibleArea(CGRect(origin: landed, size: window.size), displays)
    }

    func testShowsOneSliverInEveryArrangement() {
        let external = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let laptop = CGSize(width: 1512, height: 982)
        let arrangements: [String: CGPoint] = [
            "right, top": CGPoint(x: 2560, y: 0),
            "right, bottom": CGPoint(x: 2560, y: 458),
            "right, lower": CGPoint(x: 2560, y: 900),
            "left, top": CGPoint(x: -1512, y: 0),
            "left, bottom": CGPoint(x: -1512, y: 458),
            "above": CGPoint(x: 500, y: -982),
            "below": CGPoint(x: 500, y: 1440),
            "below, left edges aligned": CGPoint(x: 0, y: 1440),
        ]
        for (name, origin) in arrangements {
            let displays = [external, CGRect(origin: origin, size: laptop)]
            for home in displays {
                let window = CGRect(x: home.minX + 50, y: home.minY + 60, width: 1200, height: 800)
                XCTAssertLessThanOrEqual(sliver(window, displays), Parking.tallestSliver, name)
            }
        }
    }

    func testSingleDisplayExpectsOneSliver() {
        XCTAssertEqual(sliver(window, [main]), Parking.tallestSliver)
    }

    func testRecognizesEveryMeasuredTitleBarHeight() {
        let external = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        for height: CGFloat in [1, 28, 38, 41, 52, 90] {
            let landed = CGRect(x: 2559, y: 1440 - height, width: 920, height: 492)
            XCTAssertTrue(Parking.isParked(landed, displays: [external]), "\(height)")
        }
    }

    func testRecognizesParkedWindows() {
        let landed = CGRect(x: 1511, y: 942, width: 800, height: 600)
        XCTAssertTrue(Parking.isParked(landed, displays: [main]))
        XCTAssertTrue(Parking.isParked(landed.offsetBy(dx: -2310, dy: 12), displays: [main]))
        XCTAssertFalse(Parking.isParked(window, displays: [main]))
        XCTAssertFalse(Parking.isParked(landed.offsetBy(dx: -100, dy: 0), displays: [main]))
    }

    func testNoDisplaysLeavesWindowAlone() {
        XCTAssertEqual(Parking.origin(for: window, displays: []), window.origin)
    }
}

final class StatsTests: XCTestCase {
    func testRanks() {
        let stats = Stats((1...100).map(Double.init).shuffled())
        XCTAssertEqual(stats?.median, 50)
        XCTAssertEqual(stats?.p95, 95)
        XCTAssertEqual(stats?.max, 100)
    }

    func testEmpty() { XCTAssertNil(Stats([])) }
    func testSingle() { XCTAssertEqual(Stats([7])?.p95, 7) }
}

final class JournalTests: XCTestCase {
    func testRoundTripAndRemove() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("journal.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertNil(try Journal.load(from: url))
        let journal = Journal(entries: [.init(pid: 42, windowID: 7, origin: CGPoint(x: -10.5, y: 20))])
        try journal.save(to: url)
        XCTAssertEqual(try Journal.load(from: url), journal)
        try Journal.remove(at: url)
        XCTAssertNil(try Journal.load(from: url))
    }

    func testReadsJournalWithoutSizes() throws {
        let old = Data(#"{"entries":[{"pid":1,"windowID":2,"x":3,"y":4}]}"#.utf8)
        let entry = try JSONDecoder().decode(Journal.self, from: old).entries[0]
        XCTAssertEqual(entry.frame(currentSize: CGSize(width: 5, height: 6)), CGRect(x: 3, y: 4, width: 5, height: 6))
    }

    func testDropsEntriesWhoseWindowIsGoneOrReused() {
        let entries = [1, 2, 3].map { Journal.Entry(pid: 10, windowID: $0, origin: .zero) }
        let kept = Journal(entries: entries).keeping(windowsOwnedBy: [1: 10, 2: 99])
        XCTAssertEqual(kept.entries.map(\.windowID), [1])
    }
}

final class EpochTests: XCTestCase {
    func testAdvanceSupersedesEarlierWork() {
        let epoch = Epoch()
        let submitted = epoch.current
        XCTAssertEqual(epoch.current, submitted)
        epoch.advance()
        XCTAssertNotEqual(epoch.current, submitted)
    }

    func testConcurrentAdvancesAreAllCounted() {
        let epoch = Epoch()
        DispatchQueue.concurrentPerform(iterations: 1000) { _ in epoch.advance() }
        XCTAssertEqual(epoch.current, 1000)
    }
}
