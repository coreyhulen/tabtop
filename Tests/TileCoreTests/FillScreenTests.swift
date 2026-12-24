// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class FillScreenTests: DeskTestCase {
    private func setUpDesk(_ kind: LayoutKind = .even) -> (mac: FakeMac, desk: Desk, tab: TabID) {
        let mac = FakeMac([external])
        for id: WindowID in 1...2 { mac.add(id, "app\(id)", CGRect(x: CGFloat(id) * 100, y: 200, width: 900, height: 700)) }
        var desk = start(mac, [external])
        let tab = desk.workspaces.strips[0].activeID
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 1)
        desk.setLayout(kind, of: tab)
        mac.run(&desk, now: 1)
        return (mac, desk, tab)
    }

    private var whole: CGRect { external.usableWithoutStrip(StripLayout.compactHeight) }

    func testFillingCoversTheStripAndSurvivesTabSwitches() throws {
        var (mac, desk, tab) = setUpDesk()
        let before = mac.frames
        try desk.perform(.fillScreen(1, true))
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[1], whole)
        XCTAssertEqual(whole.minY, external.usable.minY - StripLayout.compactHeight)
        XCTAssertEqual(whole.maxY, external.usable.maxY)
        XCTAssertEqual(desk.filledDisplays, ["ext"])
        let other = desk.workspaces.addTab()!
        desk.workspaces.select(other)
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.filledDisplays, [])
        desk.workspaces.select(tab)
        mac.run(&desk, now: 4)
        XCTAssertEqual(mac.frames[1], whole)
        XCTAssertEqual(desk.filledDisplays, ["ext"])
        try desk.perform(.fillScreen(1, false))
        mac.run(&desk, now: 5)
        XCTAssertEqual(mac.frames, before)
        XCTAssertEqual(desk.filledDisplays, [])
    }

    func testAFreeWindowGetsItsOldFrameBack() throws {
        var (mac, desk, _) = setUpDesk(.free)
        let before = mac.frames
        try desk.perform(.fillScreen(1, true))
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[1], whole)
        try desk.perform(.fillScreen(1, false))
        mac.run(&desk, now: 3)
        XCTAssertEqual(mac.frames, before)
    }

    func testMaximizingAFilledWindowBringsTheStripBack() throws {
        var (mac, desk, _) = setUpDesk()
        try desk.perform(.fillScreen(1, true))
        try desk.perform(.maximizeWindow(1, true))
        mac.run(&desk, now: 2)
        XCTAssertFalse(desk.isFilling(1))
        XCTAssertEqual(mac.frames[1], external.usable)
    }

    func testMaximizingOrFillingAnotherWindowEndsTheFirst() throws {
        var (_, desk, _) = setUpDesk()
        try desk.perform(.fillScreen(1, true))
        try desk.perform(.maximizeWindow(2, true))
        XCTAssertEqual(desk.filledDisplays, [])
        try desk.perform(.fillScreen(1, true))
        try desk.perform(.fillScreen(2, true))
        XCTAssertFalse(desk.isFilling(1))
        XCTAssertTrue(desk.isFilling(2))
    }

    func testTheStripReturnsWhenTheFilledWindowIsMinimizedOrTheDesktopShows() throws {
        var (mac, desk, _) = setUpDesk()
        try desk.perform(.fillScreen(1, true))
        try desk.perform(.showDesktop("ext", true))
        XCTAssertEqual(desk.filledDisplays, [])
        try desk.perform(.showDesktop("ext", false))
        XCTAssertEqual(desk.filledDisplays, ["ext"])
        mac.run(&desk, now: 2)
        mac.minimized = [1]
        _ = desk.observe(mac.infos(), arrival: .existing, versions: [:], now: 3)
        XCTAssertEqual(desk.filledDisplays, [])
    }

    func testTheShortcutTurnsItOnAndOff() throws {
        var (_, desk, _) = setUpDesk()
        XCTAssertEqual(desk.action(for: .fillScreen), .fillScreen(1, true))
        try desk.perform(.fillScreen(1, true))
        XCTAssertEqual(desk.action(for: .fillScreen), .fillScreen(1, false))
    }

    func testFillingIsSavedAndLayoutsFromOlderVersionsLoad() throws {
        var layout = TabLayout(kind: .even)
        layout.maximized = 1
        let old = try JSONEncoder().encode(layout)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("fillsScreen"))
        XCTAssertNil(try JSONDecoder().decode(TabLayout.self, from: old).filled)
        layout.fillsScreen = true
        XCTAssertEqual(try JSONDecoder().decode(TabLayout.self, from: JSONEncoder().encode(layout)).filled, 1)
    }

    func testFullScreenWindowsCoverOnlyTheDisplayTheyShowOn() {
        let desk = Desk(displays: [external, laptopRight])
        XCTAssertEqual(desk.displays(showing: [1: laptopRight.bounds]), ["lap"])
        XCTAssertEqual(desk.displays(showing: [:]), [])
    }
}

final class StripRevealTests: DeskTestCase {
    private let height = StripLayout.compactHeight
    private let away = CGPoint(x: 500, y: 700)

    private func update(_ reveal: inout StripReveal, _ covers: [DisplayID: StripCover], _ pointer: CGPoint, inUse: Set<DisplayID> = []) {
        reveal.update(covers: covers, displays: [external, laptopRight], height: height, pointer: pointer, inUse: inUse)
    }

    func testTheStripShowsAtTheTopEdgeAndStaysWhileThePointerIsNear() {
        for cover in [StripCover.fullScreen, .filled] {
            var reveal = StripReveal()
            update(&reveal, ["ext": cover], away)
            XCTAssertFalse(reveal.isShown(on: "ext"))
            XCTAssertTrue(reveal.isShown(on: "lap"))
            let strip = reveal.frame(on: external, height: height, isDragging: false)
            update(&reveal, ["ext": cover], CGPoint(x: 500, y: strip.midY))
            XCTAssertFalse(reveal.isShown(on: "ext"), "only the edge reveals it")
            update(&reveal, ["ext": cover], CGPoint(x: 500, y: 0))
            XCTAssertTrue(reveal.isShown(on: "ext"))
            update(&reveal, ["ext": cover], CGPoint(x: 500, y: strip.midY))
            XCTAssertTrue(reveal.isShown(on: "ext"))
            update(&reveal, ["ext": cover], away)
            XCTAssertFalse(reveal.isShown(on: "ext"))
            update(&reveal, [:], away)
            XCTAssertTrue(reveal.isShown(on: "ext"))
        }
    }

    func testTheEdgeOfOneDisplayDoesNotRevealAnother() {
        var reveal = StripReveal()
        update(&reveal, ["ext": .filled, "lap": .fullScreen], CGPoint(x: 3000, y: laptopRight.bounds.minY))
        XCTAssertFalse(reveal.isShown(on: "ext"))
        XCTAssertTrue(reveal.isShown(on: "lap"))
    }

    func testAStripInUseStays() {
        var reveal = StripReveal()
        update(&reveal, ["ext": .filled], away, inUse: ["ext"])
        XCTAssertTrue(reveal.isShown(on: "ext"))
        update(&reveal, ["ext": .filled], away)
        XCTAssertFalse(reveal.isShown(on: "ext"))
    }

    func testClickingTheTabOfAFilledWindowDoesNotHideTheStripUnderThePointer() {
        var reveal = StripReveal()
        update(&reveal, [:], away)
        let onStrip = CGPoint(x: 500, y: external.usable.minY - height / 2)
        update(&reveal, ["ext": .filled], onStrip)
        XCTAssertTrue(reveal.isShown(on: "ext"))
        update(&reveal, ["ext": .filled], away)
        XCTAssertFalse(reveal.isShown(on: "ext"))
    }

    func testInFullScreenTheStripLeavesRoomForTheMenuBarAndTheTitleBar() {
        var reveal = StripReveal()
        let usual = external.usable.minY - height
        XCTAssertEqual(reveal.frame(on: external, height: height, isDragging: false).minY, usual)
        update(&reveal, ["ext": .fullScreen], away)
        XCTAssertGreaterThanOrEqual(reveal.frame(on: external, height: height, isDragging: false).minY, usual + Desk.titleBarHeight)
    }

    func testAFilledStripStaysClearOfAMenuBarThatHidesItselfExceptWhileDragging() {
        let area = DisplayArea(id: "ext", bounds: external.bounds, usable: external.bounds).reservingStrip(height)
        var reveal = StripReveal()
        reveal.update(covers: ["ext": .filled], displays: [area], height: height, pointer: away, inUse: [])
        XCTAssertEqual(reveal.frame(on: area, height: height, isDragging: false).minY, StripReveal.menuBarHeight)
        XCTAssertEqual(reveal.frame(on: area, height: height, isDragging: true).minY, 0)
    }
}
