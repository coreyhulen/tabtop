// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class ParkTargetTests: XCTestCase {
    let display = DisplayArea(bounds: CGRect(x: 0, y: 0, width: 1512, height: 982),
                              usable: CGRect(x: 0, y: 38, width: 1512, height: 874))
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)

    func testTargetsOnOneDisplay() {
        XCTAssertEqual(ParkTarget.current.origin(for: window, displays: [display]), CGPoint(x: 1511, y: 981))
        XCTAssertEqual(ParkTarget.usableBottomRight.origin(for: window, displays: [display]), CGPoint(x: 1511, y: 911))
        XCTAssertEqual(ParkTarget.displayBottomLeft.origin(for: window, displays: [display]), CGPoint(x: -799, y: 981))
    }

    func testNoDisplaysLeavesWindowAlone() {
        for target in ParkTarget.allCases {
            XCTAssertEqual(target.origin(for: window, displays: []), window.origin)
        }
    }

    func testFlipsAppKitRectangles() {
        let primary = CGRect(x: 0, y: 70, width: 1512, height: 874)
        XCTAssertEqual(DisplayArea.topLeftOrigin(fromAppKit: primary, primaryHeight: 982), display.usable)
        let above = CGRect(x: 0, y: 982, width: 1920, height: 1080)
        XCTAssertEqual(DisplayArea.topLeftOrigin(fromAppKit: above, primaryHeight: 982).origin, CGPoint(x: 0, y: -1080))
    }

    func testComparesOnlyWindowsThatAnsweredEverywhere() {
        let totals = ParkComparison.totals([
            .current: [1: 100, 2: 5000],
            .usableBottomRight: [1: 40],
            .displayBottomLeft: [1: 60, 2: 1],
        ])
        XCTAssertEqual(totals.map(\.visibleArea), [100, 40, 60])
        XCTAssertEqual(ParkComparison.best(totals), [.usableBottomRight])
    }

    func testHiddenMenuBarIsNotADisplayChange() {
        let fullScreen = DisplayArea(bounds: display.bounds, usable: display.bounds)
        XCTAssertEqual(DisplayArea.keepingKnownBars([fullScreen], from: [display]), [display])
        let largerDock = DisplayArea(bounds: display.bounds, usable: CGRect(x: 0, y: 38, width: 1512, height: 700))
        XCTAssertEqual(DisplayArea.keepingKnownBars([largerDock], from: [display]), [largerDock])
        let resized = DisplayArea(bounds: CGRect(x: 0, y: 0, width: 1800, height: 1169), usable: display.usable)
        XCTAssertEqual(DisplayArea.keepingKnownBars([resized], from: [display]), [resized])
    }

    func testReportsTies() {
        let totals = ParkComparison.totals([
            .current: [1: 40], .usableBottomRight: [1: 40], .displayBottomLeft: [1: 60],
        ])
        XCTAssertEqual(ParkComparison.best(totals), [.current, .usableBottomRight])
    }

    func testNoSharedWindowsHasNoBest() {
        let totals = ParkComparison.totals([.current: [1: 40]])
        XCTAssertTrue(totals.isEmpty)
        XCTAssertTrue(ParkComparison.best(totals).isEmpty)
    }
}
