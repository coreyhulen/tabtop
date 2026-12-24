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
