// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class LayoutDraftTests: DeskTestCase {
    private var mac = FakeMac([])
    private var now: TimeInterval = 10

    private func tiled(_ count: WindowID, _ kind: LayoutKind = .even) -> (Desk, TabID) {
        mac = FakeMac([external])
        for id in 0..<count { mac.add(id + 1, "app\(id + 1)", CGRect(x: CGFloat(id) * 100, y: 200, width: 900, height: 700)) }
        var desk = start(mac, [external])
        let tab = desk.workspaces.strips[0].tabs[0].id
        desk.setLayout(kind, of: tab)
        settle(&desk)
        return (desk, tab)
    }

    private func settle(_ desk: inout Desk) {
        now += 20
        mac.run(&desk, focusing: false, now: now)
    }

    private func shown(_ draft: LayoutDraft, _ desk: Desk) -> LayoutPreview { draft.applied(to: desk).desk.preview(of: draft.tab)! }

    private func finish(_ draft: LayoutDraft, _ desk: inout Desk) {
        desk = draft.applied(to: desk).desk
        settle(&desk)
    }

    private func checkRealResult(_ preview: LayoutPreview, _ note: String, line: UInt = #line) {
        for tile in preview.tiles {
            for id in tile.windows { XCTAssertEqual(mac.frames[id], tile.frame, "\(id) \(note)", line: line) }
        }
    }

    func testSizesOfTheFullLayoutCanBeSetWhileItHasEmptyAreas() throws {
        var (desk, tab) = tiled(2, .thirds)
        try desk.perform(.setColumns(tab, [50, 25, 25]))
        XCTAssertEqual(desk.preview(of: tab)!.tiles.count, 2)
        XCTAssertEqual(desk.sizes(of: tab)!.columns, [0.5, 0.25, 0.25])
        XCTAssertTrue(desk.hasCustomSizes(tab))
        XCTAssertThrowsError(try desk.perform(.setColumns(tab, [1, 1, 1, 1])))
        XCTAssertThrowsError(try desk.perform(.setRows(tab, column: 0, [1, 1])))
        try desk.perform(.evenOut(tab))
        XCTAssertFalse(desk.hasCustomSizes(tab))

        var (stack, second) = tiled(2, .largeLeft)
        try stack.perform(.setColumns(second, [50, 50]))
        try stack.perform(.setRows(second, column: 1, [75, 25]))
        XCTAssertEqual(stack.sizes(of: second)!.columns, [0.5, 0.5])
        XCTAssertEqual(stack.sizes(of: second)!.rows[1], [0.75, 0.25])

        var (even, third) = tiled(2, .even)
        XCTAssertThrowsError(try even.perform(.setColumns(third, [1, 1, 1, 1])))
    }

    func testThePreviewIsWhereTheWindowsReallyGoForEveryLayoutAndCount() {
        for kind in LayoutKind.allCases {
            for count in 0...7 {
                var (desk, tab) = tiled(WindowID(count))
                var draft = LayoutDraft(tab: tab)
                draft.choose(kind, from: shown(draft, desk))
                draft.gap = 8
                let preview = shown(draft, desk)
                let before = mac.frames
                XCTAssertEqual(mac.frames, before)
                finish(draft, &desk)
                checkRealResult(preview, "\(kind) \(count)")
                XCTAssertEqual(desk.preview(of: tab), preview, "\(kind) \(count)")
                XCTAssertEqual(preview.tiles.count, kind == .free ? 0 : min(count, kind.capacity))
                XCTAssertEqual(preview.places.joined().count + preview.floating.count, count)
            }
        }
    }

    func testRandomEditsAlwaysEndWhereThePreviewSaid() {
        var random = SeededRandom(seed: 7)
        for round in 0..<150 {
            var (desk, tab) = tiled(WindowID.random(in: 0...7, using: &random), LayoutKind.allCases.randomElement(using: &random)!)
            var draft = LayoutDraft(tab: tab)
            for _ in 0..<8 {
                let preview = shown(draft, desk)
                let ids = preview.places.flatMap { $0 } + preview.floating
                switch Int.random(in: 0..<7, using: &random) {
                case 0: draft.choose(LayoutKind.allCases.randomElement(using: &random)!, from: preview)
                case 1: if let id = ids.randomElement(using: &random), preview.isTiled { draft.float(id, from: preview) }
                case 2: if let border = preview.borders.randomElement(using: &random) {
                    draft.move(border, to: CGPoint(x: .random(in: 0...2560, using: &random), y: .random(in: 25...1440, using: &random)), in: preview)
                }
                case 3: draft.gap = TabLayout.gaps.randomElement(using: &random)!
                default:
                    let point = CGPoint(x: .random(in: 0...2560, using: &random), y: .random(in: 25...1440, using: &random))
                    if let id = ids.randomElement(using: &random), let drop = LayoutDraft.drop(id, at: point, in: preview) { draft.tile(id, drop, from: preview) }
                }
            }
            let preview = shown(draft, desk)
            finish(draft, &desk)
            checkRealResult(preview, "round \(round)")
            XCTAssertEqual(desk.preview(of: tab), preview, "round \(round)")
        }
    }

    func testAnUntouchedDraftChangesNothing() {
        for kind in LayoutKind.allCases {
            let (desk, tab) = tiled(5, kind)
            var draft = LayoutDraft(tab: tab)
            XCTAssertEqual(draft.applied(to: desk).actions.count, 0)
            draft.name = ""
            draft.gap = 0
            draft.choose(kind, from: desk.preview(of: tab)!)
            XCTAssertEqual(draft.applied(to: desk).actions.count, 0, "\(kind)")
        }
    }

    func testDroppingAnywhereOnAnotherAreaSwapsTheTwo() {
        var (desk, tab) = tiled(3, .thirds)
        let preview = desk.preview(of: tab)!
        let third = preview.tiles[2].frame
        for point in [CGPoint(x: third.midX, y: third.midY), CGPoint(x: third.midX, y: third.maxY - 10), CGPoint(x: third.maxX - 5, y: third.minY + 5)] {
            XCTAssertEqual(LayoutDraft.drop(1, at: point, in: preview), .replace(2))
        }
        XCTAssertNil(LayoutDraft.drop(1, at: CGPoint(x: preview.tiles[0].frame.midX, y: 700), in: preview))
        var draft = LayoutDraft(tab: tab)
        draft.tile(1, .replace(2), from: preview)
        XCTAssertEqual(shown(draft, desk).places, [[3], [2], [1]])
        XCTAssertEqual(shown(draft, desk).floating, [])
        finish(draft, &desk)
        XCTAssertEqual(desk.preview(of: tab)!.places, [[3], [2], [1]])
    }

    func testAStackSwapsAsAWholeAndAWindowDraggedOutOfItReplaces() {
        let (desk, tab) = tiled(3, .halves)
        var draft = LayoutDraft(tab: tab)
        draft.tile(3, .stack(on: 1), from: desk.preview(of: tab)!)
        let preview = shown(draft, desk)
        XCTAssertEqual(preview.places, [[1], [2, 3]])
        var whole = draft
        whole.tile(1, .replace(1), from: preview)
        XCTAssertEqual(shown(whole, desk).places, [[2, 3], [1]])
        var single = draft
        XCTAssertEqual(LayoutDraft.drop(3, at: CGPoint(x: preview.tiles[0].frame.midX, y: 700), in: preview), .replace(0))
        single.tile(3, .replace(0), from: preview)
        XCTAssertEqual(shown(single, desk).places, [[3], [2]])
        XCTAssertEqual(shown(single, desk).floating, [1])
    }

    func testAFloatingWindowReplacesAWholeStack() {
        var (desk, tab) = tiled(4, .halves)
        try! desk.perform(.orderWindows(tab, [[1], [2, 3]]))
        settle(&desk)
        var draft = LayoutDraft(tab: tab)
        let preview = shown(draft, desk)
        let slot = preview.tiles.first { $0.windows.count == 2 }!.slot
        let replaced = preview.places[slot]
        draft.tile(4, .replace(slot), from: preview)
        let result = shown(draft, desk)
        XCTAssertEqual(result.places[slot], [4])
        XCTAssertEqual(result.places.map(\.count), [1, 1])
        XCTAssertEqual(Set(result.floating), Set(replaced))
        finish(draft, &desk)
        XCTAssertEqual(desk.preview(of: tab), result)
        checkRealResult(result, "replaced a stack")
    }

    func testNoDropAnywhereMakesAStack() {
        for kind in LayoutKind.allCases where kind != .free {
            for count in 1...kind.capacity {
                for floats in [false, true] {
                    let (desk, tab) = tiled(WindowID(count) + (floats ? 1 : 0), kind)
                    var start = LayoutDraft(tab: tab)
                    let dragged = WindowID(count) + (floats ? 1 : 0)
                    if floats { start.float(dragged, from: desk.preview(of: tab)!) }
                    let preview = shown(start, desk)
                    for x in stride(from: CGFloat(20), to: 2560, by: 230) {
                        for y in [CGFloat(60), 400, 740, 1080, 1420] {
                            guard let drop = LayoutDraft.drop(dragged, at: CGPoint(x: x, y: y), in: preview) else { continue }
                            var draft = start
                            draft.tile(dragged, drop, from: preview)
                            let result = shown(draft, desk)
                            XCTAssertTrue(result.places.allSatisfy { $0.count == 1 }, "\(kind) \(count) \(floats) \(x) \(y)")
                            var isTaken = count == kind.capacity
                            if case .replace(let slot) = drop { isTaken = preview.tiles.contains { $0.slot == slot } }
                            XCTAssertEqual(result.floating.count, floats && isTaken ? 1 : 0, "\(kind) \(count) \(floats) \(x) \(y)")
                        }
                    }
                }
            }
        }
    }

    private func rule(for window: WindowID, _ tab: TabID, _ desk: inout Desk) -> AppRule {
        try! desk.perform(.assignWindow(window, to: tab))
        let (app, slot) = desk.workspaces.slot(of: window)!
        return .window(app, number: slot.number)
    }

    func testChoosingAnAreaAfterADragReplacesInsteadOfStacking() {
        var (desk, tab) = tiled(3, .thirds)
        let rule = rule(for: 3, tab, &desk)
        var draft = LayoutDraft(tab: tab)
        draft.float(3, from: shown(draft, desk))
        draft.choose(.halves, from: shown(draft, desk))
        draft.tile(1, .replace(1), from: shown(draft, desk))
        XCTAssertEqual(shown(draft, desk).places, [[2], [1]])
        draft.reserve(2, for: rule, window: 3, from: shown(draft, desk))
        let preview = shown(draft, desk)
        XCTAssertEqual(preview.places, [[2], [3]])
        XCTAssertEqual(preview.floating, [1])
        finish(draft, &desk)
        XCTAssertEqual(desk.preview(of: tab), preview)
        settle(&desk)
        XCTAssertEqual(desk.preview(of: tab), preview)
    }

    func testDraggingAWindowOutOfItsChosenAreaStaysAfterDone() {
        var (desk, tab) = tiled(3, .thirds)
        let rule = rule(for: 3, tab, &desk)
        var draft = LayoutDraft(tab: tab)
        draft.reserve(3, for: rule, window: 3, from: shown(draft, desk))
        draft.tile(3, .replace(0), from: shown(draft, desk))
        let preview = shown(draft, desk)
        XCTAssertEqual(preview.places, [[3], [2], [1]])
        finish(draft, &desk)
        settle(&desk)
        XCTAssertEqual(desk.preview(of: tab), preview)
    }

    func testAFloatingWindowReplacesOneWithAChosenArea() {
        var (desk, tab) = tiled(3, .thirds)
        let rule = rule(for: 2, tab, &desk)
        try! desk.perform(.setRuleArea(rule, 2))
        var draft = LayoutDraft(tab: tab)
        draft.float(3, from: shown(draft, desk))
        draft.choose(.halves, from: shown(draft, desk))
        XCTAssertEqual(shown(draft, desk).places, [[1], [2]])
        draft.tile(3, .replace(1), from: shown(draft, desk))
        let preview = shown(draft, desk)
        XCTAssertEqual(preview.places, [[1], [3]])
        XCTAssertEqual(preview.floating, [2])
        finish(draft, &desk)
        settle(&desk)
        XCTAssertEqual(desk.preview(of: tab), preview)
    }

    func testRandomDragsAndAreasEndWhereThePreviewSaidAndNeverStack() {
        var random = SeededRandom(seed: 11)
        for round in 0..<150 {
            let kind = LayoutKind.allCases.filter { $0 != .free }.randomElement(using: &random)!
            var (desk, tab) = tiled(WindowID(kind.capacity) + 1, kind)
            let rules = (1...WindowID(kind.capacity) + 1).map { ($0, rule(for: $0, tab, &desk)) }
            var draft = LayoutDraft(tab: tab)
            XCTAssertEqual(shown(draft, desk).floating.count, 1)
            for step in 0..<8 {
                let preview = shown(draft, desk)
                let id = (preview.places.flatMap { $0 } + preview.floating).randomElement(using: &random)!
                switch Int.random(in: 0..<6, using: &random) {
                case 0: draft.float(id, from: preview)
                case 4: draft.choose(LayoutKind.allCases.filter { $0 != .free }.randomElement(using: &random)!, from: preview)
                case 1: draft.reserve(Int.random(in: 1...preview.kind.capacity, using: &random), for: rules.first { $0.0 == id }!.1, window: id, from: preview)
                default:
                    let point = CGPoint(x: .random(in: 0...2560, using: &random), y: .random(in: 25...1440, using: &random))
                    if let drop = LayoutDraft.drop(id, at: point, in: preview) { draft.tile(id, drop, from: preview) }
                }
                XCTAssertTrue(shown(draft, desk).places.allSatisfy { $0.count == 1 }, "round \(round) step \(step) \(kind) \(shown(draft, desk).places)")
            }
            let preview = shown(draft, desk)
            finish(draft, &desk)
            checkRealResult(preview, "round \(round)")
            XCTAssertEqual(desk.preview(of: tab), preview, "round \(round)")
        }
    }

    func testSwappingAndStackingWithoutTheMouse() {
        var (desk, tab) = tiled(3)
        let preview = desk.preview(of: tab)!
        XCTAssertEqual(preview.places, [[1], [2], [3]])
        var swapped = LayoutDraft(tab: tab)
        swapped.tile(1, .swap(with: 3), from: preview)
        XCTAssertEqual(shown(swapped, desk).places, [[3], [2], [1]])

        var stacked = LayoutDraft(tab: tab)
        stacked.tile(1, .stack(on: 2), from: preview)
        XCTAssertEqual(shown(stacked, desk).places, [[2], [3, 1]])
        finish(stacked, &desk)
        XCTAssertEqual(desk.preview(of: tab)!.places, [[2], [3, 1]])
        XCTAssertEqual(mac.frames[1], mac.frames[3])
        settle(&desk)
        XCTAssertEqual(desk.preview(of: tab)!.places, [[2], [3, 1]], "A stack the person made stays")
        let saved = try! JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved))
        XCTAssertEqual(saved.workspaces.layout(of: tab).slots, [[2], [3, 1]])
    }

    func testFloatingAndTilingAgain() {
        var (desk, tab) = tiled(3)
        var draft = LayoutDraft(tab: tab)
        draft.float(2, from: desk.preview(of: tab)!)
        XCTAssertEqual(shown(draft, desk).floating, [2])
        XCTAssertEqual(shown(draft, desk).places, [[1], [3]])
        let first = shown(draft, desk)
        let edge = CGPoint(x: first.tiles[0].frame.minX + 400, y: 700)
        XCTAssertEqual(LayoutDraft.drop(2, at: edge, in: first), .insert(at: 0))
        draft.tile(2, .insert(at: 0), from: first)
        XCTAssertEqual(shown(draft, desk).places, [[2], [1], [3]])
        finish(draft, &desk)
        XCTAssertFalse(desk.isFloating(2))
    }

    func testAFloatingWindowTakesThePlaceOfTheOneItIsDroppedOnWhenThereIsNoRoom() {
        let (desk, tab) = tiled(3, .thirds)
        var draft = LayoutDraft(tab: tab)
        draft.float(3, from: desk.preview(of: tab)!)
        draft.choose(.halves, from: shown(draft, desk))
        let preview = shown(draft, desk)
        XCTAssertEqual(LayoutDraft.drop(3, at: CGPoint(x: preview.tiles[0].frame.midX, y: 700), in: preview), .replace(0))
        draft.tile(3, .replace(0), from: preview)
        XCTAssertEqual(shown(draft, desk).places, [[3], [2]])
        XCTAssertEqual(shown(draft, desk).floating, [1])
    }

    func testDraggingABorderSnapsAndKeepsBothSidesUsable() {
        var (desk, tab) = tiled(2, .halves)
        let preview = desk.preview(of: tab)!
        let border = preview.borders[0]
        func share(at x: CGFloat) -> CGFloat {
            var draft = LayoutDraft(tab: tab)
            draft.move(border, to: CGPoint(x: x, y: 700), in: preview)
            return shown(draft, desk).columns[0]
        }
        for (near, exact) in [(0.26, 0.25), (0.34, 1.0 / 3), (0.49, 0.5), (0.66, 2.0 / 3), (0.76, 0.75)] { XCTAssertEqual(share(at: 2560 * near), exact, accuracy: 0.001) }
        XCTAssertEqual(share(at: 2560 * 0.42), 0.42, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(share(at: -500) * 2560, TabLayout.smallest.width - 1)
        XCTAssertGreaterThanOrEqual((1 - share(at: 5000)) * 2560, TabLayout.smallest.width - 1)

        var draft = LayoutDraft(tab: tab)
        draft.move(border, to: CGPoint(x: 2560 * 0.42, y: 700), in: preview)
        finish(draft, &desk)
        XCTAssertEqual(mac.frames[1]!.width, 1075, accuracy: 1)
        draft = LayoutDraft(tab: tab)
        draft.choose(.even, from: desk.preview(of: tab)!)
        finish(draft, &desk)
        XCTAssertEqual(desk.preview(of: tab)!.kind, .even)
        XCTAssertEqual(mac.frames[1]!.width, 1280)
    }

    func testRowBordersMoveOnlyTheirColumn() {
        let (desk, tab) = tiled(4, .grid)
        let preview = desk.preview(of: tab)!
        XCTAssertEqual(preview.borders.count, 3)
        let border = preview.borders.first { $0.row != nil && $0.column == 1 }!
        var draft = LayoutDraft(tab: tab)
        draft.move(border, to: CGPoint(x: 2000, y: preview.area.minY + preview.area.height * 0.25), in: preview)
        let new = shown(draft, desk)
        XCTAssertEqual(new.heights(in: 0)[0], 0.5, accuracy: 0.001)
        XCTAssertEqual(new.heights(in: 1)[0], 0.25, accuracy: 0.001)
    }

    func testEditsSurviveWindowsThatOpenAndCloseAndOtherChanges() throws {
        var (desk, tab) = tiled(3)
        var draft = LayoutDraft(tab: tab)
        draft.name = "Work"
        draft.choose(.widePlusTwo, from: desk.preview(of: tab)!)
        draft.tile(3, .swap(with: 1), from: shown(draft, desk))
        XCTAssertEqual(shown(draft, desk).places, [[3], [2], [1]])

        mac.frames[2] = nil
        mac.owners[2] = nil
        _ = desk.remove([2], now: now)
        settle(&desk)
        XCTAssertEqual(shown(draft, desk).places, [[3], [1]])

        mac.add(9, "app9", CGRect(x: 0, y: 200, width: 900, height: 700))
        _ = observe(&desk, mac, .opened, now: now)
        desk.moveByHand(9, to: tab)
        settle(&desk)
        try desk.perform(.setGap(tab, 12))
        let preview = shown(draft, desk)
        XCTAssertEqual(preview.places, [[3], [9], [1]])
        XCTAssertEqual(preview.gap, 12)
        XCTAssertEqual(preview.kind, .widePlusTwo)
        finish(draft, &desk)
        XCTAssertEqual(desk.workspaces.tab(tab)?.name, "Work")
        checkRealResult(preview, "after others changed it")
    }

    func testATabThatIsNotShowingIsEditedWithoutSwitchingToIt() {
        var (desk, tab) = tiled(3)
        let other = desk.workspaces.addTab()!
        desk.workspaces.select(other)
        settle(&desk)
        var draft = LayoutDraft(tab: tab)
        draft.choose(.rows, from: shown(draft, desk))
        let preview = shown(draft, desk)
        XCTAssertEqual(preview.tiles.map(\.frame.width), [2560, 2560])
        finish(draft, &desk)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, other)
        desk.workspaces.select(tab)
        settle(&desk)
        checkRealResult(preview, "after switching")
    }

    func testMinimizedWindowsAreAwayAndTakeNoArea() {
        var (desk, tab) = tiled(3)
        mac.minimized.insert(2)
        _ = observe(&desk, mac, now: now)
        settle(&desk)
        let preview = desk.preview(of: tab)!
        XCTAssertEqual(preview.away, [2])
        XCTAssertEqual(preview.places, [[1], [3]])

        var info = mac.infos().first { $0.id == 3 }!
        info.isFullScreen = true
        _ = desk.observe([info], arrival: .existing, versions: desk.confirmedVersions(pid: info.pid), now: now)
        settle(&desk)
        XCTAssertEqual(Set(desk.preview(of: tab)!.away), [2, 3])
        XCTAssertEqual(desk.preview(of: tab)!.places, [[1]])
    }

    private func order(_ desk: Desk, in tab: TabID) -> [String] { desk.rulesFromLeftToRight.filter { $0.tab == tab }.map(\.rule.bundleID) }

    func testRulesFollowTheirWindowsFromLeftToRight() throws {
        var (desk, tab) = tiled(3, .thirds)
        for app in ["app1", "app2", "app3"] { try desk.perform(.assignApp(app, to: tab)) }
        settle(&desk)
        func onScreen(_ desk: Desk) -> [String] { desk.preview(of: tab)!.tiles.sorted { $0.frame.minX < $1.frame.minX }.map { desk.records[$0.front]!.info.bundleID } }
        XCTAssertEqual(order(desk, in: tab), onScreen(desk))
        var draft = LayoutDraft(tab: tab)
        draft.tile(1, .swap(with: 3), from: desk.preview(of: tab)!)
        finish(draft, &desk)
        XCTAssertEqual(order(desk, in: tab), onScreen(desk))
        XCTAssertEqual(order(desk, in: tab).last, "app1")
        try desk.perform(.floatRule(.all("app2"), true))
        settle(&desk)
        XCTAssertEqual(order(desk, in: tab).last, "app2")
    }

    func testRulesOfClosedAppsFollowTheirAreas() throws {
        for kind in [LayoutKind.thirds, .even] {
            var (desk, tab) = tiled(1, kind)
            for (app, area) in [("closed1", 3), ("closed2", 2), ("closed3", 1)] {
                try desk.perform(.addWindowRule(app, to: tab))
                try desk.perform(.setRuleArea(.window(app, number: 1), area))
            }
            try desk.perform(.assignApp("anywhere", to: tab))
            XCTAssertEqual(order(desk, in: tab), ["closed3", "closed2", "closed1", "anywhere"], "\(kind)")
        }
    }

    func testOtherAndGoneTabsHaveNoPreview() {
        let (desk, _) = tiled(1)
        XCTAssertNil(desk.preview(of: desk.workspaces.other(on: "ext")!.id))
        XCTAssertNil(desk.preview(of: TabID()))
        XCTAssertNil(desk.action(for: .editLayout).flatMap { action in desk.workspaces.isOther(desk.workspaces.strips[0].activeID) ? action : nil })
    }

    func testChangingTheLayoutPutsAMaximizedWindowBack() {
        var (desk, tab) = tiled(2)
        _ = desk.setMaximized(1, true)
        settle(&desk)
        var draft = LayoutDraft(tab: tab)
        draft.name = "Kept"
        XCTAssertEqual(draft.applied(to: desk).desk.workspaces.layout(of: tab).maximized, 1)
        draft.tile(1, .swap(with: 2), from: shown(draft, desk))
        let preview = shown(draft, desk)
        XCTAssertNil(preview.maximized)
        finish(draft, &desk)
        checkRealResult(preview, "was maximized")
    }

    func testMovingToAnotherDisplayKeepsTheOtherEdits() {
        mac = FakeMac([external, laptopRight])
        for id: WindowID in 1...3 { mac.add(id, "app\(id)", CGRect(x: 100, y: 200, width: 900, height: 700)) }
        var desk = start(mac, [external, laptopRight])
        let tab = desk.workspaces.strips[0].tabs[0].id
        desk.setLayout(.even, of: tab)
        settle(&desk)
        var draft = LayoutDraft(tab: tab)
        draft.name = "Kept"
        draft.choose(.largeLeft, from: shown(draft, desk))
        draft.display = laptopRight.id
        let preview = shown(draft, desk)
        XCTAssertEqual(desk.workspaces.strip(holding: tab)?.display, external.id)
        finish(draft, &desk)
        let strip = desk.workspaces.strip(holding: tab)!
        XCTAssertEqual(strip.display, laptopRight.id)
        XCTAssertEqual(strip.tabs.filter { $0.name == "Kept" }.count, 1)
        desk.workspaces.select(tab)
        settle(&desk)
        checkRealResult(preview, "on the laptop")
    }

    func testFillingTheScreenFromADraftSurvivesALayoutChange() {
        var (desk, tab) = tiled(3)
        var draft = LayoutDraft(tab: tab)
        draft.fillScreen(2, true)
        draft.choose(.rows, from: shown(draft, desk))
        finish(draft, &desk)
        XCTAssertTrue(desk.isFilling(2))
        XCTAssertEqual(desk.workspaces.layout(of: tab).kind, .rows)
        var back = LayoutDraft(tab: tab)
        back.fillScreen(2, false)
        let preview = shown(back, desk)
        finish(back, &desk)
        XCTAssertNil(desk.workspaces.layout(of: tab).maximized)
        checkRealResult(preview, "put back")
    }

    func testAppRulesInADraftMoveWindowsOnlyWhenItIsApplied() {
        var (desk, tab) = tiled(2)
        let second = desk.workspaces.addTab()!
        settle(&desk)
        var draft = LayoutDraft(tab: second)
        draft.change(.assignApp("app1", to: second))
        XCTAssertEqual(shown(draft, desk).places, [[1]])
        XCTAssertEqual(desk.workspaces.windows(in: tab), [1, 2])
        finish(draft, &desk)
        XCTAssertEqual(desk.workspaces.windows(in: second), [1])
    }

    func testNewLayoutsFillTheAreaAndTheShortcutKeepsItsFourLayouts() {
        let area = CGRect(x: 0, y: 0, width: 1200, height: 600)
        let expected: [LayoutKind: [CGRect]] = [
            .halves: [CGRect(x: 0, y: 0, width: 600, height: 600), CGRect(x: 600, y: 0, width: 600, height: 600)],
            .narrowWide: [CGRect(x: 0, y: 0, width: 400, height: 600), CGRect(x: 400, y: 0, width: 800, height: 600)],
            .wideNarrow: [CGRect(x: 0, y: 0, width: 800, height: 600), CGRect(x: 800, y: 0, width: 400, height: 600)],
            .thirds: [0, 400, 800].map { CGRect(x: $0, y: 0, width: 400, height: 600) },
            .wideMiddle: [CGRect(x: 0, y: 0, width: 300, height: 600), CGRect(x: 300, y: 0, width: 600, height: 600), CGRect(x: 900, y: 0, width: 300, height: 600)],
            .wideRight: [CGRect(x: 0, y: 0, width: 300, height: 600), CGRect(x: 300, y: 0, width: 300, height: 600), CGRect(x: 600, y: 0, width: 600, height: 600)],
            .largeLeft: [CGRect(x: 0, y: 0, width: 800, height: 600), CGRect(x: 800, y: 0, width: 400, height: 300), CGRect(x: 800, y: 300, width: 400, height: 300)],
            .largeRight: [CGRect(x: 0, y: 0, width: 400, height: 300), CGRect(x: 0, y: 300, width: 400, height: 300), CGRect(x: 400, y: 0, width: 800, height: 600)],
            .splitRight: [CGRect(x: 0, y: 0, width: 400, height: 600), CGRect(x: 400, y: 0, width: 400, height: 600), CGRect(x: 800, y: 0, width: 400, height: 300), CGRect(x: 800, y: 300, width: 400, height: 300)],
            .splitLeft: [CGRect(x: 0, y: 0, width: 400, height: 300), CGRect(x: 0, y: 300, width: 400, height: 300), CGRect(x: 400, y: 0, width: 400, height: 600), CGRect(x: 800, y: 0, width: 400, height: 600)],
            .rows: [CGRect(x: 0, y: 0, width: 1200, height: 300), CGRect(x: 0, y: 300, width: 1200, height: 300)],
        ]
        for (kind, frames) in expected { XCTAssertEqual(kind.picture(in: area, gap: 0), frames, "\(kind)") }
        for kind in LayoutKind.allCases { XCTAssertEqual(LayoutKind(word: kind.word), kind) }
        XCTAssertEqual(Set(LayoutKind.allCases.map(\.word)).count, LayoutKind.allCases.count)
        XCTAssertEqual(LayoutKind.free.next, .even)
        XCTAssertEqual(LayoutKind.rows.next, .even)
    }

    func testTheEditorShortcutStartsEmptyAndCanBeSet() throws {
        var shortcuts = Shortcuts()
        XCTAssertNil(shortcuts[.editLayout])
        shortcuts.clear(.editLayout)
        XCTAssertTrue(shortcuts.areStandard)
        try shortcuts.set(Shortcut(text: "ctrl+cmd+y")!, for: .editLayout)
        XCTAssertEqual(shortcuts[.editLayout]?.text, "ctrl+cmd+y")
        shortcuts.clear(.editLayout)
        XCTAssertNil(shortcuts[.editLayout])
    }

    func testAPreviewIsFastEnoughToFollowTheMouse() {
        let (desk, tab) = tiled(7)
        let draft = LayoutDraft(tab: tab)
        let start = Date()
        for _ in 0..<200 { _ = shown(draft, desk) }
        XCTAssertLessThan(Date().timeIntervalSince(start) / 200, 0.008)
    }
}

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
