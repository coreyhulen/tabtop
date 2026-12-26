// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class FakeMac {
    var frames: [WindowID: CGRect] = [:]
    var owners: [WindowID: (pid: Int32, bundle: String)] = [:]
    var minimized: Set<WindowID> = []
    var displays: [CGRect]
    var focused: WindowID?
    var smallest: [WindowID: CGSize] = [:]
    var fixedSize: Set<WindowID> = []
    var dialogs: Set<WindowID> = []
    var refusesSizes: Set<WindowID> = []
    var moves = 0
    var sizeStep: [WindowID: CGFloat] = [:]
    var titles: [WindowID: String] = [:]
    var ownHeight: [WindowID: CGFloat] = [:]
    var aspect: [WindowID: CGFloat] = [:]
    var ignoresPositionAfterSizing: Set<WindowID> = []

    func applyOwnHeightsKeepingTheBottom() {
        for (id, height) in ownHeight {
            let frame = frames[id]!
            frames[id] = CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
        }
    }

    init(_ displays: [DisplayArea]) { self.displays = displays.map(\.bounds) }

    func add(_ id: WindowID, _ bundle: String, _ frame: CGRect) {
        frames[id] = frame
        owners[id] = (Int32(bundle.hashValue & 0x7fff), bundle)
    }

    func infos() -> [WindowInfo] {
        frames.keys.sorted().map {
            WindowInfo(id: $0, pid: owners[$0]!.pid, bundleID: owners[$0]!.bundle, frame: frames[$0]!,
                       isMinimized: minimized.contains($0), isResizable: !fixedSize.contains($0), title: titles[$0], isDialog: dialogs.contains($0))
        }
    }

    func apply(_ order: MoveOrder) -> CGRect {
        var frame = frames[order.window]!
        frame.origin = order.origin
        moves += 1
        if let size = order.size, !refusesSizes.contains(order.window) {
            let least = smallest[order.window] ?? .zero
            frame.size = CGSize(width: max(size.width, least.width), height: max(size.height, least.height))
            if let ratio = aspect[order.window] { frame.size.height = frame.width / ratio }
            if ignoresPositionAfterSizing.contains(order.window) { frame.origin.y = order.origin.y + size.height - frame.height }
            if let step = sizeStep[order.window] {
                frame.size = CGSize(width: (frame.width / step).rounded(.down) * step, height: (frame.height / step).rounded(.down) * step)
            }
        }
        let bottom = displays.filter { $0.minX < frame.maxX && $0.maxX > frame.minX }.map(\.maxY).max() ?? 0
        frame.origin.y = min(frame.origin.y, bottom - 28)
        frames[order.window] = frame
        return frame
    }

    func run(_ desk: inout Desk, focusing: Bool = true, now: TimeInterval, dropping: Double = 0) {
        let plan = desk.plan(focusing: focusing, now: now)
        var learned = false
        for (orders, shown) in [(plan.shows, true), (plan.parks, false)] {
            for order in orders where Double.random(in: 0..<1) >= dropping {
                if desk.confirm(order, landed: apply(order), asShown: shown) { learned = true }
            }
        }
        if let focus = plan.focus { focused = focus }
        if learned { run(&desk, focusing: false, now: now, dropping: dropping) }
    }
}

extension Desk {
    mutating func freeEveryTab() { workspaces.allTabs.forEach { setLayout(.free, of: $0) } }

    mutating func addFreeTab(on display: DisplayID? = nil) -> TabID {
        let tab = workspaces.addTab(on: display)!
        setLayout(.free, of: tab)
        return tab
    }
}

extension Desk {
    func other(on display: DisplayID = "ext") -> TabID { workspaces.other(on: display)!.id }
    func active(on display: DisplayID = "ext") -> TabID { workspaces.strip(on: display)!.activeID }
}

class DeskTestCase: XCTestCase {
    let external = DisplayArea(id: "ext", bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                               usable: CGRect(x: 0, y: 25, width: 2560, height: 1415)).reservingStrip()
    let laptopRight = DisplayArea(id: "lap", bounds: CGRect(x: 2560, y: 458, width: 1512, height: 982),
                                  usable: CGRect(x: 2560, y: 496, width: 1512, height: 944)).reservingStrip()
    let laptopAlone = DisplayArea(id: "lap", bounds: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                  usable: CGRect(x: 0, y: 38, width: 1512, height: 944)).reservingStrip()

    let big = CGRect(x: 0, y: 25, width: 2560, height: 1415)
    let small = CGRect(x: 300, y: 200, width: 800, height: 600)

    func start(_ mac: FakeMac, _ displays: [DisplayArea], saved: SavedDesk? = nil, journal: Journal? = nil,
               grouped: Bool = true) -> Desk {
        var desk = Desk(displays: displays, saved: saved, journal: journal)
        if saved == nil { desk.freeEveryTab() }
        _ = desk.observe(mac.infos(), arrival: .existing, versions: [:], now: 0)
        mac.run(&desk, focusing: false, now: 0)
        guard grouped && saved == nil else { return desk }
        for strip in desk.workspaces.strips {
            for id in desk.workspaces.windows(in: desk.workspaces.other(on: strip.display)!.id) { desk.moveByHand(id, to: strip.tabs[0].id) }
        }
        mac.run(&desk, focusing: false, now: 0)
        return desk
    }

    func observe(_ desk: inout Desk, _ mac: FakeMac, _ arrival: Desk.Arrival = .existing, byUser: Bool = false,
                         now: TimeInterval) -> Outcome {
        var versions: [WindowID: Int] = [:]
        for pid in Set(mac.owners.values.map(\.pid)) { versions.merge(desk.confirmedVersions(pid: pid)) { $1 } }
        return desk.observe(mac.infos(), arrival: arrival, versions: versions, byUser: byUser, now: now)
    }

    func check(_ desk: Desk, _ mac: FakeMac, _ note: String = "", line: UInt = #line) {
        for (id, frame) in mac.frames {
            if desk.workspaces.isVisible(id) {
                XCTAssertTrue(Fit.close(frame, desk.records[id]!.home), "\(id) not home \(note)", line: line)
                XCTAssertTrue(Fit.isReachable(frame, desk.displays), "\(id) unreachable \(note)", line: line)
                let area = Fit.display(for: frame, desk.displays)!
                let top = desk.isFilling(id) ? area.usableWithoutStrip(StripLayout.compactHeight).minY : area.usable.minY
                XCTAssertGreaterThanOrEqual(frame.minY, top - 2, "\(id) under strip \(note)", line: line)
            } else {
                XCTAssertLessThanOrEqual(Parking.visibleSize(frame, desk.displays.map(\.bounds)).width, 1,
                                         "\(id) not parked \(note)", line: line)
            }
        }
    }

}

final class DeskTests: DeskTestCase {
    func testFirstLaunchPutsEverythingInOneTabBelowTheStrip() {
        let mac = FakeMac([external])
        mac.add(1, "a", big)
        mac.add(2, "b", small)
        let desk = start(mac, [external])
        XCTAssertEqual(desk.workspaces.windows(in: desk.workspaces.strips[0].activeID), [1, 2])
        XCTAssertEqual(mac.frames[1], external.usable)
        XCTAssertEqual(mac.frames[2], small)
        check(desk, mac)
    }

    func testRestoreUsesOriginalFrames() {
        let mac = FakeMac([external])
        mac.add(1, "a", big)
        mac.add(2, "b", small)
        var desk = start(mac, [external])
        _ = desk.addFreeTab()
        mac.run(&desk, now: 1)
        check(desk, mac)
        XCTAssertTrue(desk.journalChanged)
        XCTAssertEqual(desk.journal().entries.map(\.size), [big.size, small.size])
        XCTAssertFalse(desk.journalChanged)
        for order in desk.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames, [1: big, 2: small])
    }

    func testDroppedMovesAreSentAgain() {
        let mac = FakeMac([external])
        for id: WindowID in 1...6 { mac.add(id, "app\(id)", small.offsetBy(dx: CGFloat(id) * 10, dy: 0)) }
        var desk = start(mac, [external])
        let tabs = [desk.workspaces.strips[0].activeID, desk.addFreeTab(), desk.addFreeTab()]
        for id: WindowID in 1...6 { desk.moveByHand(id, to: tabs[Int(id) % 3]) }
        for step in 0..<300 {
            desk.workspaces.select(tabs.randomElement()!)
            mac.run(&desk, now: Double(step), dropping: 0.6)
        }
        for step in 0..<3 { mac.run(&desk, now: 400 + Double(step)) }
        XCTAssertFalse(desk.hasUnfinishedMoves)
        check(desk, mac)
        XCTAssertTrue(desk.plan(focusing: false, now: 500).isEmpty)
    }

    func testLateConfirmationOfAnOldMoveIsIgnored() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        let first = desk.workspaces.strips[0].activeID
        let second = desk.addFreeTab()
        let park = desk.plan(focusing: false, now: 1).parks[0]
        desk.workspaces.select(first)
        let show = desk.plan(focusing: false, now: 1).shows[0]
        desk.confirm(park, landed: nil, asShown: false)
        XCTAssertTrue(desk.hasUnfinishedMoves)
        desk.confirm(show, landed: nil, asShown: true)
        XCTAssertFalse(desk.hasUnfinishedMoves)
        desk.workspaces.select(second)
        XCTAssertEqual(desk.plan(focusing: false, now: 2).parks.count, 1)
    }

    func testUserMoveBecomesTheNewPlace() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        mac.frames[1] = CGRect(x: 900, y: 300, width: 700, height: 500)
        XCTAssertFalse(observe(&desk, mac, now: 1).needsPlan)
        XCTAssertEqual(desk.restoreOrders()[0].origin, CGPoint(x: 900, y: 300))
        mac.frames[1] = big
        XCTAssertTrue(observe(&desk, mac, now: 2).needsPlan)
        mac.run(&desk, focusing: false, now: 2)
        check(desk, mac)
        XCTAssertEqual(desk.restoreOrders()[0].size, big.size)
    }

    func testStaleFrameReadingIsIgnored() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        var old = mac.infos()
        old[0].frame.origin.x += 500
        _ = desk.observe(old, arrival: .existing, versions: [1: -1], now: 1)
        XCTAssertEqual(desk.records[1]?.home, small)
    }

    func testAppThatKeepsMovingUnderTheStripIsNotFoughtForever() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        var corrections = 0
        for step in 0..<20 {
            mac.frames[1] = big
            if observe(&desk, mac, now: Double(step) * 0.1).needsPlan {
                corrections += 1
                mac.run(&desk, focusing: false, now: Double(step) * 0.1)
            }
        }
        XCTAssertEqual(corrections, 3)
    }

    func testReachingAWindowInAnotherTabSwitchesToIt() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        let outcome = desk.focusChanged(to: 2, previousIsGone: false, now: 10)
        XCTAssertTrue(outcome.needsPlan)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, second)
        mac.run(&desk, now: 10)
        XCTAssertEqual(mac.focused, 2)
        XCTAssertEqual(desk.focusChanged(to: 2, previousIsGone: false, now: 10.1), Outcome())
        check(desk, mac)
    }

    func testEchoOfAnOldFocusDoesNotSwitchBack() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.workspaces.select(second)
        mac.run(&desk, now: 10)
        desk.workspaces.select(first)
        mac.run(&desk, now: 10.05)
        let outcome = desk.focusChanged(to: 2, previousIsGone: false, now: 10.1)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        XCTAssertTrue(outcome.refocus)
    }

    func testClosingAWindowDoesNotFollowMacOSToAnotherTab() {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 9)
        XCTAssertTrue(desk.focusChanged(to: 2, previousIsGone: true, now: 10).refocus)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        mac.frames[1] = nil
        XCTAssertTrue(desk.remove([1], now: 10).refocus || desk.focused != 1)
        _ = desk.focusChanged(to: 2, previousIsGone: false, now: 10.1)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        _ = desk.focusChanged(to: 2, previousIsGone: false, now: 12)
        XCTAssertNotEqual(desk.workspaces.strips[0].activeID, first)
    }

    func testRefocusingGivesUpInsteadOfLooping() {
        var desk = twoTabs().desk
        var refocuses = 0
        for step in 0..<50 where desk.focusChanged(to: 2, previousIsGone: true, now: 10 + Double(step) * 0.05).refocus {
            refocuses += 1
        }
        XCTAssertEqual(refocuses, 4)
    }

    private func twoTabs() -> (mac: FakeMac, desk: Desk, first: TabID, second: TabID) {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        mac.add(2, "b", big)
        mac.add(3, "a", small.offsetBy(dx: 40, dy: 40))
        var desk = start(mac, [external])
        let first = desk.workspaces.strips[0].activeID
        let second = desk.addFreeTab()
        desk.moveByHand(2, to: second)
        desk.workspaces.select(first)
        mac.run(&desk, now: 1)
        return (mac, desk, first, second)
    }

    func testNewWindowOfAnAssignedAppSwitchesUnlessItStaysPut() {
        for stays in [false, true] {
            let (mac, start, first, second) = twoTabs()
            var desk = start
            desk.workspaces.setAppRule("mail", tab: second)
            desk.workspaces.setStayPut("mail", stays)
            mac.add(9, "mail", small)
            XCTAssertTrue(observe(&desk, mac, .opened, now: 10).needsPlan)
            XCTAssertEqual(desk.workspaces.windows[9], second)
            XCTAssertEqual(desk.workspaces.strips[0].activeID, stays ? first : second)
            _ = desk.focusChanged(to: 9, previousIsGone: false, now: 10.2)
            XCTAssertEqual(desk.workspaces.strips[0].activeID, stays ? first : second)
            mac.run(&desk, now: 10.3)
            check(desk, mac)
        }
    }

    func testPickedAppOpensInThePickingTabDespiteItsRule() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.workspaces.setAppRule("mail", tab: second)
        XCTAssertEqual(desk.pick("mail", now: 9), .launch)
        mac.add(9, "mail", small)
        _ = observe(&desk, mac, .opened, now: 10)
        XCTAssertEqual(desk.workspaces.windows[9], first)
    }

    func testRulesSortExistingWindowsWithoutSwitching() {
        let mac = FakeMac([external])
        var desk = Desk(displays: [external])
        let first = desk.workspaces.strips[0].activeID
        let mail = desk.addFreeTab()
        desk.workspaces.select(first)
        desk.workspaces.setAppRule("mail", tab: mail)
        desk.workspaces.setAppRule("editor", tab: first)
        mac.add(1, "mail", small)
        mac.add(2, "other", small)
        _ = observe(&desk, mac, now: 0)
        mac.run(&desk, focusing: false, now: 0)
        XCTAssertEqual(desk.workspaces.windows, [1: mail, 2: desk.other()])
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        check(desk, mac)
    }

    func testLateTitleMovesOnlyNewWindowsNotPlacedByHand() {
        let (_, start, first, second) = twoTabs()
        var desk = start
        desk.workspaces.addTitleRule(bundleID: "web", contains: "docs", tab: second)
        var info = WindowInfo(id: 9, pid: 5, bundleID: "web", frame: small, title: "")
        _ = desk.observe([info], arrival: .opened, versions: [:], now: 10)
        XCTAssertEqual(desk.workspaces.windows[9], desk.other())
        info.title = "My Docs"
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 11)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        desk.moveByHand(9, to: first)
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 12)
        XCTAssertEqual(desk.workspaces.windows[9], first)
    }

    func testMinimizedWindowsAreLeftAloneThenPutBack() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        mac.minimized = [1]
        _ = observe(&desk, mac, now: 10)
        desk.workspaces.select(second)
        let plan = desk.plan(focusing: false, now: 11)
        XCTAssertFalse(plan.parks.contains { $0.window == 1 })
        mac.minimized = []
        XCTAssertTrue(observe(&desk, mac, now: 12).needsPlan)
        mac.run(&desk, focusing: false, now: 12)
        mac.run(&desk, focusing: false, now: 12)
        check(desk, mac)
        XCTAssertNotEqual(first, second)
    }

    func testAppThatSnapsItsSizeKeepsItsOriginalFrame() {
        let mac = FakeMac([external])
        mac.add(1, "terminal", big)
        var desk = Desk(displays: [external])
        _ = observe(&desk, mac, now: 0)
        let order = desk.plan(focusing: false, now: 0).shows[0]
        let snapped = CGRect(origin: order.origin, size: CGSize(width: 2555, height: 1370))
        desk.confirm(order, landed: snapped, asShown: true)
        mac.frames[1] = snapped
        XCTAssertFalse(observe(&desk, mac, now: 1).needsPlan)
        XCTAssertEqual(desk.restoreOrders()[0].size, big.size)
    }

    func testRestartKeepsTabsWindowsAndActiveTab() throws {
        let (mac, desk, first, second) = twoTabs()
        let data = try JSONEncoder().encode(desk.saved)
        for order in desk.restoreOrders() { _ = mac.apply(order) }
        let again = start(mac, [external], saved: try JSONDecoder().decode(SavedDesk.self, from: data))
        XCTAssertEqual(again.workspaces.windows, [1: first, 2: second, 3: first])
        XCTAssertEqual(again.workspaces.strips, desk.workspaces.strips)
        check(again, mac)
    }

    func testReusedWindowNumberIsTreatedAsNew() {
        let (_, desk, first, second) = twoTabs()
        let mac = FakeMac([external])
        mac.add(2, "someone else", small)
        let again = start(mac, [external], saved: desk.saved)
        XCTAssertEqual(again.workspaces.windows[2], again.other())
        XCTAssertNotEqual(first, second)
    }

    func testCrashRecoveryBringsParkedWindowsBack() {
        let (mac, crashed, _, _) = twoTabs()
        var desk = crashed
        let journal = desk.journal()
        XCTAssertTrue(Parking.isParked(mac.frames[2]!, displays: [external.bounds]))
        let next = start(mac, [external], journal: journal)
        check(next, mac)
        for order in next.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames[2], big)
        XCTAssertEqual(mac.frames[1], small)
    }

    func testCrashRecoveryOnADifferentDisplaySetup() {
        let (mac, crashed, _, _) = twoTabs()
        var desk = crashed
        let journal = desk.journal()
        mac.displays = [laptopAlone.bounds]
        let next = start(mac, [laptopAlone], journal: journal)
        check(next, mac)
        for order in next.restoreOrders() {
            let frame = mac.apply(order)
            XCTAssertTrue(Fit.isReachable(frame, [laptopAlone]), "\(order.window)")
        }
    }

    func testParkedWindowWithNoSavedPositionIsBroughtOnScreen() {
        let mac = FakeMac([external])
        mac.add(1, "a", CGRect(x: 2559, y: 1412, width: 800, height: 600))
        let desk = start(mac, [external])
        check(desk, mac)
    }

    func testJournalKeepsWindowsNotSeenYet() {
        var desk = Desk(displays: [external], journal: Journal(entries: [.init(pid: 1, windowID: 77, origin: .zero)]))
        XCTAssertEqual(desk.journal().entries.map(\.windowID), [77])
        XCTAssertEqual(desk.journal(ofUnrestored: []).entries.map(\.windowID), [77])
    }

    func testDraggingAWindowToAnotherDisplayJoinsItsTab() {
        let mac = FakeMac([external, laptopRight])
        mac.add(1, "a", small)
        var desk = start(mac, [external, laptopRight])
        mac.frames[1] = CGRect(x: 2700, y: 700, width: 800, height: 600)
        _ = observe(&desk, mac, byUser: true, now: 1)
        XCTAssertEqual(desk.workspaces.windows[1], desk.workspaces.strip(on: "lap")?.activeID)
        XCTAssertEqual(desk.workspaces.focusedDisplay, "lap")
    }

    func testMovingATabToAnotherDisplayTakesItsWindows() {
        let mac = FakeMac([external, laptopRight])
        mac.add(1, "a", big)
        var desk = start(mac, [external, laptopRight])
        desk.workspaces.moveTab(desk.workspaces.windows[1]!, toDisplay: "lap")
        mac.run(&desk, now: 1)
        XCTAssertEqual(mac.frames[1], laptopRight.usable)
        check(desk, mac)
    }

    func testClosingAndOpeningTheLaptopRestoresFrames() {
        let mac = FakeMac([external, laptopRight])
        mac.add(1, "a", CGRect(x: 100, y: 100, width: 1800, height: 1200))
        mac.add(2, "b", CGRect(x: 2700, y: 700, width: 900, height: 600))
        var desk = start(mac, [external, laptopRight])
        let before = mac.frames
        let strips = desk.workspaces.strips
        let steps: [[DisplayArea]] = [[external], [laptopAlone], [external], [external, laptopRight]]
        for (index, setup) in steps.enumerated() {
            mac.displays = setup.map(\.bounds)
            desk.displaysChanged(to: setup)
            mac.run(&desk, now: Double(index))
            check(desk, mac, "setup \(index)")
        }
        XCTAssertEqual(mac.frames, before)
        XCTAssertEqual(desk.workspaces.strips, strips)
    }

    func testRapidDisplayChangesLoseNothing() {
        let mac = FakeMac([external, laptopRight])
        for id: WindowID in 1...8 {
            mac.add(id, "app\(id)", CGRect(x: CGFloat(id) * 400, y: 600, width: 900, height: 700))
        }
        var desk = start(mac, [external, laptopRight])
        for id: WindowID in 1...4 { desk.moveByHand(id, to: desk.addFreeTab(on: id % 2 == 0 ? "ext" : "lap")) }
        mac.run(&desk, now: 0)
        let setups: [[DisplayArea]] = [[external, laptopRight], [external], [laptopAlone], []]
        for step in 0..<200 {
            let setup = setups.randomElement()!
            if !setup.isEmpty { mac.displays = setup.map(\.bounds) }
            desk.displaysChanged(to: setup)
            mac.run(&desk, now: Double(step), dropping: 0.5)
        }
        for setup in setups.prefix(3) {
            mac.displays = setup.map(\.bounds)
            desk.displaysChanged(to: setup)
            mac.run(&desk, now: 1000)
            check(desk, mac)
            XCTAssertEqual(desk.workspaces.windows.count, 8)
        }
    }

    func testWakeWithNoChangePutsEverythingBack() {
        let (mac, start, _, _) = twoTabs()
        var desk = start
        let before = mac.frames
        mac.frames = mac.frames.mapValues { $0.offsetBy(dx: -300, dy: 0) }
        desk.displaysChanged(to: desk.displays)
        mac.run(&desk, focusing: false, now: 5)
        XCTAssertEqual(mac.frames, before)
    }
}
