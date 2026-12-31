// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI
@testable import TileCore
import XCTest
@testable import TabtopUI

final class LayoutEditorTests: XCTestCase {
    private static let windows: [(app: String, title: String, file: String)] = [
        ("Notes", "Planting calendar", "/System/Applications/Notes.app"), ("Safari", "Seed catalog", "/Applications/Safari.app"),
        ("Calendar", "Spring", "/System/Applications/Calendar.app"), ("Mail", "Order confirmed", "/System/Applications/Mail.app"),
        ("Maps", "Garden center", "/System/Applications/Maps.app"), ("Music", "Quiet evening", "/System/Applications/Music.app"),
        ("Photos", "Garden in May", "/System/Applications/Photos.app"),
    ]
    private static let wide = CGRect(x: 0, y: 0, width: 2560, height: 1415)
    private static let laptop = CGRect(x: 0, y: 0, width: 1512, height: 944)

    private func desk(_ count: Int, _ kind: LayoutKind = .even, screen: CGRect = wide, gap: CGFloat = 8, displays: Int = 1) -> Desk {
        let second = Self.laptop.offsetBy(dx: screen.maxX, dy: 0)
        var desk = Desk(displays: Array([DisplayArea(id: "A", bounds: screen, usable: screen), DisplayArea(id: "B", bounds: second, usable: second)][..<displays]).map { $0.reservingStrip() })
        let tab = desk.workspaces.strips[0].tabs[0].id
        for index in 0..<count {
            _ = desk.observe([info(index)], arrival: .opened, versions: [:], now: 0)
            desk.moveByHand(WindowID(index + 1), to: tab)
        }
        desk.setLayout(kind, of: tab)
        desk.setGap(gap, of: tab)
        desk.workspaces.select(tab)
        desk.arrange()
        return desk
    }

    private func info(_ index: Int) -> WindowInfo {
        WindowInfo(id: WindowID(index + 1), pid: Int32(index + 1), bundleID: Self.windows[index].app, frame: CGRect(x: 200 + 60 * index, y: 150 + 40 * index, width: 700, height: 500))
    }

    private final class RealDesk {
        var desk: Desk
        var saves = 0
        init(_ desk: Desk) { self.desk = desk }
    }

    private func model(_ desk: Desk) -> LayoutEditorModel { model(on: RealDesk(desk)) }

    private func model(on real: RealDesk) -> LayoutEditorModel {
        let desk = real.desk
        let model = LayoutEditorModel(tab: desk.workspaces.strips[0].tabs[0].id, desk: desk, look: { name in
            (name, Self.windows.first { $0.app == name }.map { NSWorkspace.shared.icon(forFile: $0.file) })
        }, tabName: { _ in "Notes / Safari" })!
        model.readTitles = { [weak model] ids in ids.forEach { model?.setTitle(Int($0) <= Self.windows.count ? Self.windows[Int($0) - 1].title : nil, of: $0) } }
        model.onSave = { [weak model] draft in
            let before = real.desk
            let result = draft.applied(to: before)
            XCTAssertFalse(result.actions.isEmpty)
            real.desk = result.desk
            real.saves += 1
            _ = model?.update(to: real.desk)
            model?.record(from: before)
        }
        model.onUndo = { [weak model] in
            guard let model, let desk = try? model.undone(on: real.desk) else { return XCTFail("It was not undone") }
            real.desk = desk
            _ = model.update(to: desk)
        }
        model.askForTitles()
        model.apps = Self.windows.map { MenuApp(bundleID: $0.app, name: $0.app) }
        return model
    }

    private func middle(_ model: LayoutEditorModel, _ slot: Int) -> CGPoint {
        let frame = model.onCanvas(model.preview.tiles[slot].frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    func testDraggingShowsATargetAndSnapsOnRelease() {
        let model = model(desk(3))
        model.drag(1, to: middle(model, 2))
        XCTAssertEqual(model.highlight?.word, "Swap")
        XCTAssertEqual(model.highlight?.frame, model.onCanvas(model.preview.tiles[2].frame))
        XCTAssertEqual(model.preview.places, [[1], [2], [3]])
        model.endDrag(at: middle(model, 2))
        XCTAssertNil(model.drag)
        XCTAssertEqual(model.preview.places, [[3], [2], [1]])

        let frame = model.onCanvas(model.preview.tiles[1].frame)
        model.drag(1, to: CGPoint(x: frame.midX, y: frame.maxY - 3))
        XCTAssertEqual(model.highlight?.word, "Swap")
        model.endDrag(at: CGPoint(x: frame.midX, y: frame.maxY - 3))
        XCTAssertEqual(model.preview.places, [[3], [1], [2]])

        let shelf = CGPoint(x: model.canvas.width + 60, y: 40)
        model.drag(2, to: shelf)
        XCTAssertEqual(model.drag?.target, .shelf)
        model.endDrag(at: shelf)
        XCTAssertEqual(model.preview.floating, [2])
        model.drag(2, to: middle(model, 0))
        XCTAssertEqual(model.highlight?.word, "Tile")
        model.endDrag(at: middle(model, 0))
        XCTAssertEqual(model.preview.floating, [])

        let before = model.preview
        model.drag(2, to: CGPoint(x: 100, y: 5000))
        model.endDrag(at: CGPoint(x: 100, y: 5000))
        XCTAssertEqual(model.preview, before)
        model.drag(2, to: shelf)
        model.cancel()
        model.drag(2, to: shelf)
        XCTAssertNil(model.drag)
        model.endDrag(at: shelf)
        XCTAssertEqual(model.preview, before)
        model.drag(2, to: shelf)
        XCTAssertNotNil(model.drag)
    }

    func testDroppingAFloatingWindowOnAFullLayoutFloatsWhatWasThere() {
        let model = model(desk(3, .thirds))
        model.put(3, .shelf)
        model.choose(.halves)
        model.drag(3, to: middle(model, 1))
        XCTAssertEqual(model.highlight?.word, "Replace")
        model.endDrag(at: middle(model, 1))
        XCTAssertEqual(model.preview.places, [[1], [3]])
        XCTAssertEqual(model.preview.floating, [2])
    }

    func testThePinButtonPinsByLaunchNumberAndUnpins() {
        let real = RealDesk(desk(3, .thirds))
        let model = model(on: real)
        XCTAssertNil(model.pin(of: 2))
        model.togglePin(2)
        XCTAssertEqual(model.pinning, 2)
        XCTAssertEqual(model.launchNumber(of: 2), 1)
        XCTAssertEqual(model.launchChoices(for: 2).map(\.title), ["1st window", "2nd window", "3rd window", "4th window"])
        model.pin(2, number: 2)
        XCTAssertNil(model.pinning)
        XCTAssertEqual(model.pin(of: 2), .window("Safari", number: 2))
        XCTAssertEqual(model.pinType(2), "2nd window")
        XCTAssertNil(model.pinType(1))
        XCTAssertEqual(model.rules.map(\.label), ["Safari, 2nd window · Middle"])
        XCTAssertEqual(real.saves, 1)
        model.drag(2, to: middle(model, 0))
        model.endDrag(at: middle(model, 0))
        XCTAssertEqual(model.rules.map(\.label), ["Safari, 2nd window · Left"])
        XCTAssertEqual(real.desk.workspaces.slots(for: "Safari").map(\.area), [1])
        model.togglePin(2)
        XCTAssertNil(model.pin(of: 2))
        XCTAssertNil(model.pinning)
        XCTAssertEqual(model.rules.count, 0)
    }

    func testThePinButtonPinsByTheTitleOfTheWindow() {
        let model = model(desk(3, .thirds))
        XCTAssertEqual(model.fullTitle(3), "Spring")
        XCTAssertFalse(model.canPin(3, title: "  "))
        XCTAssertFalse(model.canPin(3, title: "Autumn"))
        model.pin(3, title: "Autumn")
        XCTAssertNil(model.pin(of: 3))
        model.pin(3, title: "spring")
        XCTAssertEqual(model.pin(of: 3), .title("Calendar", contains: "spring"))
        XCTAssertEqual(model.pinType(3), "Title: “spring”")
        XCTAssertEqual(model.rules.map(\.label), ["Calendar, Title: “spring” · Right"])
        XCTAssertNil(model.pin(of: 1))
        model.togglePin(3)
        XCTAssertNil(model.pin(of: 3))
    }

    private func shown(_ model: LayoutEditorModel) -> [String] {
        let tiles = model.preview.tiles.map { ($0.area, $0.windows.map(String.init).joined(separator: "+")) }
        let empty = model.preview.emptyAreas.map { ($0.area, $0.waiting.map { "\($0.bundleID)?" } ?? "") }
        return (tiles + empty).sorted { $0.0 < $1.0 }.map(\.1)
    }

    func testUnusedAreasStayEmptyWithAnAddButton() {
        let model = model(desk(1, .thirds))
        XCTAssertEqual(shown(model), ["1", "", ""])
        XCTAssertEqual(shown(self.model(desk(2, .largeRight))), ["1", "2", ""])
        XCTAssertEqual(shown(self.model(desk(3, .thirds))), ["1", "2", "3"])
        XCTAssertEqual(shown(self.model(desk(2, .even))), ["1", "2"])
        XCTAssertEqual(shown(self.model(desk(0, .even))), [""])
        XCTAssertEqual(shown(self.model(desk(2, .free))), [])
    }

    func testAddingAnAppThatIsNotOpenReservesTheArea() {
        let real = RealDesk(desk(1, .thirds))
        let model = model(on: real)
        model.add("Music", to: .area(3))
        XCTAssertEqual(shown(model), ["1", "", "Music?"])
        XCTAssertEqual(model.floatingRules.count + model.otherRules.count, 0)
        XCTAssertEqual(real.saves, 1)
        var after = real.desk
        XCTAssertEqual(after.workspaces.slots(for: "Music").map(\.area), [3])
        _ = after.observe([info(5)], arrival: .opened, versions: [:], now: 9)
        after.arrange()
        XCTAssertEqual(shown(self.model(after)), ["1", "", "6"])
        model.act(.removeRule(.window("Music", number: 1)))
        XCTAssertEqual(shown(model), ["1", "", ""])
    }

    func testAddingAnAppThatIsOpenInAnotherTabBringsItsWindow() {
        var start = desk(1, .halves)
        let other = start.workspaces.addTab()!
        _ = start.observe([info(1)], arrival: .opened, versions: [:], now: 5)
        start.moveByHand(2, to: other)
        start.workspaces.select(start.workspaces.strips[0].tabs[0].id)
        start.arrange()
        let real = RealDesk(start)
        let model = model(on: real)
        model.add("Safari", to: .area(2))
        XCTAssertEqual(shown(model), ["1", "2"])
        XCTAssertEqual(model.pinType(2), "1st window")
        XCTAssertEqual(model.selected, 2)
        XCTAssertEqual(real.desk.workspaces.windows[2], model.tab)
        XCTAssertEqual(real.saves, 1)
        model.undo()
        XCTAssertEqual(real.desk.workspaces.windows[2], other)
        XCTAssertNil(real.desk.workspaces.slot(of: 2))
        XCTAssertEqual(shown(model), ["1", ""])
    }

    func testAddingAnAppThatIsAlreadyHereWaitsForItsNextWindow() {
        let model = model(desk(1, .halves))
        model.add("Notes", to: .area(2))
        XCTAssertEqual(shown(model), ["1", "Notes?"])
        XCTAssertEqual(model.pinType(1), "1st window")
        XCTAssertEqual(model.preview.emptyAreas[0].waiting, .window("Notes", number: 2))
    }

    func testFloatingTakesAppsWindowsAndTitles() {
        let model = model(desk(2, .halves))
        model.put(2, .shelf)
        model.add("Music", to: .floating)
        model.addAllWindows(of: "Maps")
        model.add("Mail", title: " Order ", to: .floating)
        XCTAssertEqual(Set(model.floatingRules.map(\.label)), ["Music, 1st window", "Maps, All windows", "Mail, Title: “Order”"])
        XCTAssertEqual(model.preview.floating, [2])
        XCTAssertEqual(shown(model), ["1", ""])
        model.toggleFloats(model.floatingRules.first { $0.app == "Music" }!)
        XCTAssertEqual(model.otherRules.map(\.label), ["Music, 1st window"])
        model.add("Mail", title: "  ", to: .floating)
        XCTAssertEqual(model.rules.count, 3)
    }

    func testDroppingOnAnEmptyAreaMovesTheWindowThereWithoutAPin() {
        let model = model(desk(2, .thirds))
        let empty = model.onCanvas(model.preview.emptyAreas[0].frame)
        let point = CGPoint(x: empty.midX, y: empty.midY)
        model.drag(1, to: point)
        XCTAssertEqual(model.highlight?.word, "Move")
        XCTAssertEqual(model.highlight?.frame, empty)
        model.endDrag(at: point)
        XCTAssertEqual(shown(model), ["", "2", "1"])
        XCTAssertNil(model.pinType(1))
        model.put(1, .place(.replace(1)))
        XCTAssertEqual(shown(model), ["", "1", "2"])
        model.put(2, .shelf)
        XCTAssertEqual(shown(model), ["", "1", ""])
        model.drag(2, to: middle(model, 0))
        XCTAssertEqual(model.highlight?.word, "Replace")
        model.put(2, .place(.replace(0)))
        XCTAssertEqual(shown(model), ["2", "1", ""])
        XCTAssertNil(model.pinType(2))
    }

    func testPinnedWindowsKeepTheirAreaWhileOthersMove() {
        let model = model(desk(3, .thirds))
        model.pin(3, number: 1)
        model.put(1, .shelf)
        XCTAssertEqual(shown(model), ["", "2", "3"])
        model.put(3, .place(.swap(with: 2)))
        XCTAssertEqual(shown(model), ["", "3", "2"])
        XCTAssertEqual(model.rules.map(\.area), [2])
        model.put(3, .place(.replace(0)))
        XCTAssertEqual(shown(model), ["3", "", "2"])
        XCTAssertEqual(model.rules.map(\.area), [1])
        model.put(3, .place(.replace(2)))
        model.put(2, .shelf)
        XCTAssertEqual(shown(model), ["", "", "3"])
        model.put(1, .place(.replace(0)))
        XCTAssertEqual(shown(model), ["1", "", "3"])
        XCTAssertNil(model.pinType(1))
        model.toggleFloating(2)
        XCTAssertEqual(shown(model), ["1", "2", "3"])
        XCTAssertEqual(model.rules.map(\.area), [3])
    }

    func testDroppingOnAnAreaThatWaitsForAnAppTradesPlaces() {
        let model = model(desk(1, .halves))
        model.add("Music", to: .area(2))
        model.put(1, .place(.replace(1)))
        XCTAssertEqual(shown(model), ["Music?", "1"])
    }

    private func middle(_ model: LayoutEditorModel, area: Int) -> CGPoint {
        let frame = model.onCanvas(model.preview.emptyAreas.first { $0.area == area }?.frame ?? model.preview.tiles.first { $0.area == area }!.frame)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func drop(_ app: String, at point: CGPoint, in model: LayoutEditorModel) -> String? {
        model.drag(model.rules.first { $0.app == app }!, to: point)
        let word = model.highlight?.word
        model.endDrag(at: point)
        XCTAssertNil(model.drag)
        return word
    }

    func testAnAppThatIsNotOpenIsDraggedToAnotherArea() {
        let real = RealDesk(desk(1, .thirds))
        let model = model(on: real)
        model.add("Music", to: .area(3))
        XCTAssertEqual(drop("Music", at: middle(model, area: 2), in: model), "Move")
        XCTAssertEqual(shown(model), ["1", "Music?", ""])
        XCTAssertEqual(real.saves, 2)
        XCTAssertNil(drop("Music", at: middle(model, area: 2), in: model))
        XCTAssertEqual(real.saves, 2)

        XCTAssertEqual(drop("Music", at: middle(model, area: 1), in: model), "Swap")
        XCTAssertEqual(shown(model), ["Music?", "1", ""])
        XCTAssertEqual(real.saves, 3)
        model.undo()
        XCTAssertEqual(shown(model), ["1", "Music?", ""])

        model.add("Mail", title: "Order", to: .area(3))
        XCTAssertEqual(drop("Mail", at: middle(model, area: 2), in: model), "Swap")
        XCTAssertEqual(shown(model), ["1", "Mail?", "Music?"])

        var after = real.desk
        _ = after.observe([info(5)], arrival: .opened, versions: [:], now: 9)
        after.arrange()
        XCTAssertEqual(shown(self.model(after)), ["1", "Mail?", "6"])
    }

    func testAnAppThatIsNotOpenTradesPlacesWithAPinnedWindowAndAStack() {
        let model = model(desk(2, .thirds))
        model.pin(1, number: 1)
        model.add("Music", to: .area(3))
        XCTAssertEqual(drop("Music", at: middle(model, area: 1), in: model), "Swap")
        XCTAssertEqual(shown(model), ["Music?", "2", "1"])
        XCTAssertEqual(model.rules.first { $0.app == "Notes" }?.area, 3)
        model.put(1, .place(.stack(on: 1)))
        XCTAssertEqual(shown(model).first, "Music?")
        let stack = shown(model)[1]
        XCTAssertEqual(drop("Music", at: middle(model, area: 2), in: model), "Swap")
        XCTAssertEqual(shown(model), [stack, "Music?", ""])
    }

    func testAnAppThatIsNotOpenIsDraggedToFloatingAndBack() {
        let model = model(desk(2, .halves))
        model.put(2, .shelf)
        model.add("Music", to: .area(2))
        let shelf = CGPoint(x: model.canvas.width + 60, y: 40)
        _ = drop("Music", at: shelf, in: model)
        XCTAssertEqual(shown(model), ["1", ""])
        XCTAssertEqual(model.floatingRules.map(\.app), ["Music"])
        XCTAssertNil(drop("Music", at: shelf, in: model))
        XCTAssertEqual(drop("Music", at: middle(model, area: 2), in: model), "Opens here")
        XCTAssertEqual(shown(model), ["1", "Music?"])
        XCTAssertTrue(model.floatingRules.isEmpty)
        _ = drop("Music", at: shelf, in: model)
        XCTAssertEqual(drop("Music", at: middle(model, area: 1), in: model), "Replace")
        XCTAssertEqual(shown(model), ["Music?", ""])
        XCTAssertEqual(Set(model.preview.floating), [1, 2])
    }

    func testAnAppAddedAsAColumnIsDraggedToTheColumnItOpensIn() {
        let real = RealDesk(desk(2))
        let model = model(on: real)
        model.add("Music", to: .column)
        XCTAssertEqual(model.otherRules.map(\.label), ["Music, 1st window · Right"])
        let first = model.onCanvas(model.preview.tiles[0].frame)
        XCTAssertEqual(drop("Music", at: CGPoint(x: first.maxX - 5, y: first.midY), in: model), "Opens here")
        XCTAssertEqual(model.otherRules.map(\.label), ["Music, 1st window · Second"])
        XCTAssertEqual(real.saves, 2)
        _ = drop("Music", at: CGPoint(x: first.maxX - 5, y: first.midY), in: model)
        XCTAssertEqual(real.saves, 2)
        var after = real.desk
        _ = after.observe([info(5)], arrival: .opened, versions: [:], now: 9)
        after.arrange()
        XCTAssertEqual(shown(self.model(after)), ["1", "6", "2"])
    }

    func testAppsThatAreNotOpenTradePlacesInATabWithoutWindows() {
        let model = model(desk(0))
        model.add("Music", to: .area(1))
        model.add("Mail", to: .column)
        XCTAssertEqual(shown(model), ["Music?", "Mail?"])
        XCTAssertTrue(model.otherRules.isEmpty)
        XCTAssertEqual(drop("Mail", at: middle(model, area: 1), in: model), "Swap")
        XCTAssertEqual(shown(model), ["Mail?", "Music?"])
        _ = drop("Music", at: CGPoint(x: model.canvas.width + 60, y: 40), in: model)
        XCTAssertEqual(shown(model), ["Mail?"])
        XCTAssertEqual(drop("Music", at: middle(model, area: 1), in: model), "Opens here")
        XCTAssertEqual(shown(model), ["Music?", "Mail?"])
    }

    func testTheSameAppIsAddedAgainWhileItIsNotOpen() {
        for kind in [LayoutKind.even, .grid] {
            let real = RealDesk(desk(0, kind))
            let model = model(on: real)
            model.add("Music", to: .area(1))
            for number in 2...4 {
                XCTAssertEqual(model.preview.canAddColumn, kind == .even)
                model.add("Music", to: kind == .even ? .column : .area(number))
                XCTAssertEqual(real.saves, number)
            }
            XCTAssertFalse(model.preview.canAddColumn)
            XCTAssertEqual(model.preview.emptyAreas.map(\.waiting), (1...4).map { .window("Music", number: $0) }, "\(kind)")
            XCTAssertTrue(model.otherRules.isEmpty)
            model.undo()
            XCTAssertEqual(real.desk.workspaces.slots(for: "Music").map(\.number), [1, 2, 3])
        }
    }

    func testColumnsAddedInATabWithoutWindowsKeepTheOrderTheyWereAddedIn() {
        let real = RealDesk(desk(0))
        let model = model(on: real)
        model.add("Music", to: .area(1))
        model.add("Music", to: .column)
        model.add("Mail", title: "Order", to: .column)
        model.add("Calendar", to: .column)
        XCTAssertEqual(model.preview.emptyAreas.map(\.waiting),
                       [.window("Music", number: 1), .window("Music", number: 2), .title("Mail", contains: "Order"), .window("Calendar", number: 1)])
        XCTAssertEqual(real.saves, 4)
        model.undo()
        XCTAssertEqual(shown(model), ["Music?", "Music?", "Mail?"])
    }

    func testChoosingTheColumnAnAppIsInKeepsTheOrder() {
        let model = model(desk(1))
        model.add("Mail", to: .column)
        model.add("Music", to: .column)
        model.put(1, .shelf)
        XCTAssertEqual(model.rules.map(\.area), [4, 4])
        XCTAssertEqual(shown(model), ["Mail?", "Music?"])
        model.chooseArea(2, for: model.rules.first { $0.app == "Music" }!)
        XCTAssertEqual(shown(model), ["Mail?", "Music?"])
        XCTAssertEqual(model.rules.map(\.area), [1, 2])
        model.chooseArea(4, for: model.rules.first { $0.app == "Music" }!)
        XCTAssertEqual(shown(model), ["Mail?", "Music?"])
        XCTAssertEqual(model.rules.map(\.area), [1, 4])
    }

    func testTheSameAppIsAddedAgainWhileItsWindowIsHere() {
        let real = RealDesk(desk(1))
        let model = model(on: real)
        model.add("Notes", to: .column)
        XCTAssertEqual(model.pinType(1), "1st window")
        XCTAssertEqual(model.otherRules.map(\.label), ["Notes, 2nd window · Right"])
        var after = real.desk
        _ = after.observe([WindowInfo(id: 9, pid: 1, bundleID: "Notes", frame: CGRect(x: 0, y: 100, width: 700, height: 500))], arrival: .opened, versions: [:], now: 9)
        after.arrange()
        XCTAssertEqual(shown(self.model(after)), ["1", "9"])
    }

    func testTheAreaMenuOfAnAppThatIsNotOpenTradesPlacesToo() {
        let model = model(desk(1, .halves))
        model.add("Music", to: .area(2))
        model.chooseArea(1, for: model.rules[0])
        XCTAssertEqual(shown(model), ["Music?", "1"])
        model.chooseArea(nil, for: model.rules[0])
        XCTAssertEqual(shown(model), ["", "1"])
        XCTAssertEqual(model.otherRules.map(\.app), ["Music"])
    }

    func testARuleForAllWindowsAndAnAppThatOpensMeanwhileAreNotDragged() {
        let real = RealDesk(desk(1, .thirds))
        let model = model(on: real)
        model.addAllWindows(of: "Maps")
        model.drag(model.rules[0], to: middle(model, area: 2))
        XCTAssertNil(model.drag)
        model.add("Music", to: .area(3))
        model.drag(model.rules.first { $0.app == "Music" }!, to: middle(model, area: 2))
        XCTAssertNotNil(model.drag)
        _ = real.desk.observe([info(5)], arrival: .opened, versions: [:], now: 9)
        real.desk.arrange()
        _ = model.update(to: real.desk)
        XCTAssertNil(model.drag)
        XCTAssertEqual(shown(model), ["1", "", "6"])
    }

    func testDraggingAnAppThatIsNotOpenIsDrawn() throws {
        for dark in [false, true] {
            let model = model(desk(1, .thirds))
            model.add("Music", to: .area(3))
            model.drag(model.rules[0], to: middle(model, area: 2))
            try picture(editor(model, dark: dark), "editor-drag-not-open-\(dark ? "dark" : "light")")
            let columns = self.model(desk(0))
            columns.add("Music", to: .area(1))
            columns.add("Music", to: .column)
            columns.add("Mail", to: .column)
            try picture(editor(columns, dark: dark), "editor-columns-not-open-\(dark ? "dark" : "light")")
        }
    }

    func testTheKeyboardReachesEmptyAreas() {
        let model = model(desk(1, .halves))
        model.move(.right)
        XCTAssertEqual(shown(model), ["", "1"])
        model.move(.right)
        XCTAssertEqual(model.preview.floating, [1])
    }

    func testBordersNextToEmptyAreasSetTheSizesOfTheFullLayout() {
        let real = RealDesk(desk(1, .halves))
        let model = model(on: real)
        for share in [0.4, 0.3, 0.25] { model.moveBorder(model.preview.borders[0], to: CGPoint(x: model.canvas.width * share, y: 100)) }
        XCTAssertEqual(model.summary, "25% / 75%")
        XCTAssertEqual(real.saves, 0)
        model.endBorder()
        XCTAssertEqual(real.saves, 1)
        XCTAssertEqual(self.model(real.desk).summary, "25% / 75%")
        model.moveBorder(model.preview.borders[0], to: CGPoint(x: model.canvas.width * 0.6, y: 100))
        model.cancel()
        model.endBorder()
        XCTAssertEqual(model.summary, "25% / 75%")
        XCTAssertEqual(real.saves, 1)
        model.undo()
        XCTAssertEqual(model.summary, "50% / 50%")
    }

    func testEmptyAreasAreDrawn() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            let model = model(desk(1, .largeLeft))
            model.add("Music", to: .area(2))
            model.add("Mail", title: "Order", to: .floating)
            try picture(editor(model, dark: dark), "editor-empty-areas-\(look)")
            try picture(editor(self.model(desk(0, .thirds)), dark: dark), "editor-nothing-open-\(look)")
            let narrow = self.model(desk(1, .grid, screen: Self.laptop))
            narrow.add("Music", to: .area(4))
            narrow.act(.assignApp("Maps", to: narrow.tab))
            try picture(editor(narrow, dark: dark, in: Self.laptop), "editor-empty-grid-\(look)")
        }
    }

    func testThePinIsBesideTheIconInEveryLayoutWithRoomForIt() {
        for kind in LayoutKind.allCases where kind != .free {
            let model = model(desk(kind.capacity, kind))
            for tile in model.preview.tiles { XCTAssertNotNil(MiniWindow.pinWidth(besideIconIn: model.onCanvas(tile.frame).size), "\(kind)") }
        }
        XCTAssertNil(MiniWindow.pinWidth(besideIconIn: CGSize(width: 200, height: 24)))
    }

    func testPinsAreDrawnPushedInAndTheChooserFits() throws {
        for dark in [false, true] {
            let model = model(desk(5, .largeLeft))
            model.put(5, .shelf)
            model.pin(1, number: 1)
            model.pin(3, title: "Spring")
            try picture(editor(model, dark: dark), "editor-pins-\(dark ? "dark" : "light")")
            let narrow = self.model(desk(4, .even))
            narrow.pin(2, number: 1)
            narrow.pin(4, title: narrow.fullTitle(4))
            narrow.pin(1, number: 3)
            narrow.put(1, .shelf)
            narrow.select(3)
            try picture(editor(narrow, dark: dark), "editor-pins-narrow-\(dark ? "dark" : "light")")
            for byTitle in [false, true] {
                let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 280, height: 190), styleMask: [.titled], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let content = NSHostingView(rootView: PinChooser(model: model, window: 2, byTitle: byTitle))
                window.contentView = content
                window.setContentSize(content.fittingSize)
                content.layoutSubtreeIfNeeded()
                settle()
                XCTAssertEqual(outside(content, of: content), [])
                try picture(window, "pin-\(byTitle ? "title" : "launch")-\(dark ? "dark" : "light")")
            }
        }
    }

    func testTheKeyboardPicksAndMovesWindows() {
        let model = model(desk(3))
        XCTAssertEqual(model.selected, 1)
        model.pick(.right)
        XCTAssertEqual(model.selected, 2)
        model.move(.right)
        XCTAssertEqual(model.preview.places, [[1], [3], [2]])
        XCTAssertEqual(model.selected, 2)
        XCTAssertEqual(model.status, "Safari is in area 3 of 3.")
        model.move(.left, stacks: true)
        XCTAssertEqual(model.preview.places, [[1], [3, 2]])
        model.pick(.down)
        XCTAssertEqual(model.selected, 3)
        model.toggleFloating(3)
        XCTAssertEqual(model.preview.floating, [3])
        model.pick(.left)
        XCTAssertEqual(model.selected, 2)
        model.pick(.right)
        XCTAssertEqual(model.selected, 3)
        model.move(.left)
        XCTAssertEqual(model.preview.places, [[1], [2], [3]])
        model.step(.right)
        XCTAssertEqual(model.preview.kind, .halves)
        model.step(.left)
        model.step(.left)
        XCTAssertEqual(model.preview.kind, .even)
    }

    func testAStackIsDrawnAndPickedFromBackToFront() {
        let model = model(desk(4, .thirds))
        model.select(3)
        model.move(.left, stacks: true)
        model.select(1)
        model.move(.right, stacks: true)
        XCTAssertEqual(model.preview.places.map(\.count), [3])
        model.put(4, .place(.insert(at: 0)))
        let stack = model.preview.tiles[1]
        XCTAssertEqual(stack.windows.count, 3)
        let order = model.backToFront(stack)
        XCTAssertEqual(order.last, stack.front)
        XCTAssertEqual(Set(order), Set(stack.windows))
        model.select(4)
        model.pick(.right)
        XCTAssertEqual(model.selected, stack.front)
        for window in order.dropLast().reversed() {
            model.pick(.up)
            XCTAssertEqual(model.selected, window)
        }
        for window in order.dropFirst() {
            model.pick(.down)
            XCTAssertEqual(model.selected, window)
        }
    }

    func testAWindowTakesTheColorOfItsAppIcon() throws {
        let model = model(desk(2))
        model.look = { name in
            (name, name == "Notes" ? NSImage(size: NSSize(width: 32, height: 32), flipped: false) { area in
                NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
                area.insetBy(dx: 8, dy: 8).fill()
                return true
            } : nil)
        }
        let red = try XCTUnwrap(model.tint(1).usingColorSpace(.sRGB))
        XCTAssertGreaterThan(red.redComponent, 0.9)
        XCTAssertLessThan(red.greenComponent, 0.2)
        XCTAssertEqual(model.tint(2), .gray)
    }

    func testMinimizedWindowsCannotBeDraggedAndFinderCan() {
        var desk = desk(2)
        let tab = desk.workspaces.strips[0].tabs[0].id
        _ = desk.observe([WindowInfo(id: 9, pid: 9, bundleID: Workspaces.finder, frame: CGRect(x: 0, y: 100, width: 300, height: 300))], arrival: .opened, versions: [:], now: 0)
        desk.moveByHand(9, to: tab)
        var gone = info(1)
        gone.isMinimized = true
        _ = desk.observe([gone], arrival: .existing, versions: [:], now: 1)
        desk.arrange()
        let model = model(desk)
        XCTAssertEqual(model.preview.away, [2])
        model.drag(2, to: CGPoint(x: 50, y: 50))
        XCTAssertNil(model.drag)
        XCTAssertNotNil(model.preview.tile(of: 9))
        model.put(9, .shelf)
        XCTAssertEqual(model.preview.floating, [9])
        model.pin(9, number: 1)
        XCTAssertEqual(model.pinType(9), "1st window")
    }

    func testEveryChangeIsSavedAndUndoneOneStepAtATime() {
        let real = RealDesk(desk(3))
        let model = model(on: real)
        let start = real.desk
        XCTAssertFalse(model.canUndo)
        let steps: [() -> Void] = [
            { model.choose(.thirds) }, { model.setIcon("leaf.fill") }, { model.gap = 16 }, { model.tilesNewWindows.toggle() },
            { model.put(1, .place(.swap(with: 3))) }, { model.put(2, .shelf) }, { model.pin(1, number: 2) }, { model.pin(3, title: "spring") },
            { model.toggleAlwaysOpensHere(1) }, { model.toggleFillScreen(1) }, { model.add("Music", to: .floating) }, { model.addAllWindows(of: "Maps") },
            { model.add("Mail", title: "Order", to: .floating) }, { model.choose(.even) },
        ]
        var desks: [Desk] = []
        for (index, step) in steps.enumerated() {
            desks.append(real.desk)
            step()
            XCTAssertEqual(real.saves, index + 1, "step \(index)")
            XCTAssertEqual(real.desk.preview(of: model.tab), model.preview, "step \(index)")
            XCTAssertTrue(model.canUndo)
        }
        for (index, before) in desks.enumerated().reversed() {
            model.undo()
            XCTAssertEqual(real.desk.config, before.config, "step \(index)")
            XCTAssertEqual(model.preview, before.preview(of: model.tab), "step \(index)")
        }
        XCTAssertFalse(model.canUndo)
        XCTAssertTrue(real.desk.hasSameSetup(as: start))
        model.undo()
        XCTAssertEqual(real.saves, steps.count)
    }

    func testChoosingWhatIsThereAlreadySavesNothing() {
        let real = RealDesk(desk(3))
        let model = model(on: real)
        model.choose(.even)
        model.gap = model.gap
        model.setIcon(nil)
        model.typeName(" ")
        model.saveName()
        XCTAssertEqual(real.saves, 0)
        XCTAssertFalse(model.canUndo)
    }

    func testTheNameIsSavedWhenTypingEnds() {
        let real = RealDesk(desk(3))
        let model = model(on: real)
        for text in ["G", "Ga", "Garden"] { model.typeName(text) }
        XCTAssertEqual(real.saves, 0)
        model.undo()
        XCTAssertNil(model.typedName)
        XCTAssertEqual(model.name, "")
        model.typeName("Garden")
        model.setIcon("leaf.fill")
        XCTAssertEqual(model.typedName, "Garden")
        model.saveName()
        XCTAssertEqual(real.desk.workspaces.tab(model.tab)?.name, "Garden")
        XCTAssertEqual(real.saves, 2)
        let editor = editor(model)
        model.typeName("Kitchen garden")
        editor.close()
        XCTAssertEqual(real.desk.workspaces.tab(model.tab)?.name, "Kitchen garden")
        model.typeName("")
        model.saveName()
        XCTAssertFalse(model.tabNow.hasOwnName)
    }

    func testUndoIsOffWhenSomethingElseChangedSince() throws {
        let real = RealDesk(desk(2))
        let model = model(on: real)
        model.choose(.rows)
        let other = try XCTUnwrap(real.desk.workspaces.addTab())
        real.desk.workspaces.select(model.tab)
        XCTAssertTrue(model.update(to: real.desk))
        XCTAssertFalse(model.canUndo)
        model.undo()
        XCTAssertThrowsError(try model.undone(on: real.desk))
        XCTAssertNotNil(real.desk.workspaces.tab(other))
        model.choose(.halves)
        XCTAssertTrue(model.canUndo)
        model.undo()
        XCTAssertEqual(model.preview.kind, .rows)
        XCTAssertFalse(model.canUndo)
    }

    func testEscapeEndsADragFirstAndThenClosesAndCommandZUndoes() throws {
        let real = RealDesk(desk(3))
        let model = model(on: real)
        var closes = 0
        let editor = LayoutEditor(model: model) { closes += 1 }
        editor.place(under: 300, in: Self.wide)
        settle()
        model.choose(.rows)
        let undo = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: editor.windowNumber, context: nil,
                                                  characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
        XCTAssertTrue(editor.performKeyEquivalent(with: undo))
        XCTAssertEqual(model.preview.kind, .even)
        model.drag(1, to: middle(model, 2))
        XCTAssertNotNil(model.drag)
        editor.cancelOperation(nil)
        XCTAssertNil(model.drag)
        XCTAssertEqual(closes, 0)
        editor.cancelOperation(nil)
        XCTAssertEqual(closes, 1)
    }

    func testAWindowsMenuChoicesAreSavedAtOnce() {
        let real = RealDesk(desk(3))
        let model = model(on: real)
        model.choose(.rows)
        model.toggleAlwaysOpensHere(2)
        XCTAssertEqual(real.desk.workspaces.slot(of: 2)?.slot.tab, model.tab)
        model.toggleAlwaysOpensHere(2)
        XCTAssertNil(real.desk.workspaces.slot(of: 2))
        XCTAssertTrue(model.canFillScreen(1))
        model.toggleFillScreen(1)
        XCTAssertTrue(real.desk.isFilling(1))
        XCTAssertEqual(model.summary, "Notes, Planting calendar fills the screen.")
        model.toggleFillScreen(1)
        XCTAssertFalse(real.desk.isFilling(1))
        XCTAssertEqual(real.desk.workspaces.layout(of: model.tab).kind, .rows)
    }

    func testOpeningAfterARestartIsChosenInTheMenuAndWithThePin() {
        let real = RealDesk(desk(3, .thirds))
        let model = model(on: real)
        model.setOpensAfterRestart(1, true)
        XCTAssertEqual(model.pinType(1), "1st window")
        XCTAssertTrue(model.opensAfterRestart(1))
        XCTAssertEqual(real.saves, 1)
        model.undo()
        XCTAssertFalse(model.opensAfterRestart(1))
        XCTAssertNil(model.pinType(1))
        model.pin(2, number: 1, opensAfterRestart: true)
        XCTAssertEqual(real.saves, 2)
        model.pin(3, title: "Spring", opensAfterRestart: true)
        XCTAssertEqual(real.saves, 3)
        XCTAssertEqual(Set(real.desk.workspaces.appsToOpenAfterRestart), ["Safari", "Calendar"])
        XCTAssertTrue(model.rules.allSatisfy(\.opensAfterRestart))
        model.setOpensAfterRestart(2, false)
        XCTAssertEqual(real.desk.workspaces.appsToOpenAfterRestart, ["Calendar"])
        XCTAssertEqual(model.pinType(2), "1st window")
    }

    func testAppsThatOpenAfterARestartAreMarked() throws {
        for dark in [false, true] {
            let model = model(desk(3, .grid))
            for window in [WindowID(1), 3] { model.setOpensAfterRestart(window, true) }
            model.add("Music", to: .area(4))
            model.act(.openAfterRestart("Music", true))
            model.add("Maps", to: .floating)
            model.act(.openAfterRestart("Maps", true))
            model.put(3, .shelf)
            try picture(editor(model, dark: dark), "editor-restart-\(dark ? "dark" : "light")")
        }
    }

    func testTheDisplayPickerPreviewsTheOtherDisplay() throws {
        let real = RealDesk(desk(3, .largeLeft, displays: 2))
        let model = model(on: real)
        model.displayName = { $0 == "A" ? "Studio Display" : "Built-in Display" }
        model.name = "Garden"
        let before = model.preview.area
        try picture(editor(model), "editor-displays")
        model.display = "B"
        XCTAssertNotEqual(model.preview.area, before)
        XCTAssertEqual(model.name, "Garden")
        XCTAssertEqual(real.desk.workspaces.strip(holding: model.tab)?.display, "B")
        try picture(editor(model), "editor-displays-moved")
        model.undo()
        XCTAssertEqual(model.preview.area, before)
        XCTAssertEqual(real.desk.workspaces.strip(holding: model.tab)?.display, "A")
    }

    func testChangesElsewhereReachTheEditorAndAClosedTabEndsIt() {
        let real = RealDesk(desk(2))
        let model = model(on: real)
        model.choose(.rows)
        var desk = real.desk
        _ = desk.observe([info(2)], arrival: .opened, versions: [:], now: 5)
        desk.moveByHand(3, to: model.tab)
        XCTAssertTrue(model.update(to: desk))
        XCTAssertEqual(model.preview.kind, .rows)
        XCTAssertEqual(model.preview.places.map(\.count), [1, 1])
        XCTAssertEqual(model.preview.floating, [3])
        XCTAssertEqual(model.title(3), "Spring")
        XCTAssertTrue(model.canUndo)
        _ = desk.workspaces.addTab()
        desk.workspaces.close(model.tab)
        XCTAssertFalse(model.update(to: desk))
    }

    func testThePanelStaysUnderItsTabAndOnItsScreen() {
        let laptop = CGRect(x: 2560, y: 0, width: 1280, height: 700)
        for x: CGFloat in [2560, 2900, 3839] {
            let frame = LayoutEditor.frame(CGSize(width: 660, height: 668), under: x, in: laptop)
            XCTAssertTrue(laptop.contains(frame), "\(frame)")
            XCTAssertEqual(frame.maxY, 696)
        }
        XCTAssertEqual(LayoutEditor.frame(CGSize(width: 660, height: 668), under: 3200, in: laptop).midX, 3200)
        XCTAssertEqual(LayoutEditor.frame(CGSize(width: 660, height: 900), under: 3200, in: laptop).height, 692)
    }

    private func settle(_ time: TimeInterval = 0.12) { RunLoop.main.run(until: Date().addingTimeInterval(time)) }

    private func editor(_ model: LayoutEditorModel, dark: Bool = false, in screen: CGRect = wide) -> LayoutEditor {
        let editor = LayoutEditor(model: model) {}
        editor.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        editor.place(under: 300, in: screen.divided(atDistance: 32, from: .maxYEdge).remainder)
        settle()
        return editor
    }

    private func picture(_ editor: NSWindow, _ name: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let view = editor.contentView!.superview!
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
                                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    private func outside(_ view: NSView, of root: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        let frame = view.convert(view.bounds, to: root)
        let isOut = view is NSControl && !(view is NSScroller) && view.enclosingScrollView == nil && !root.bounds.insetBy(dx: -1, dy: -1).contains(frame)
        return (isOut ? ["\(type(of: view)) \(frame)"] : []) + view.subviews.flatMap { outside($0, of: root) }
    }

    func testTheEditorFitsAndRendersWithEveryNumberOfWindows() throws {
        let kinds: [Int: LayoutKind] = [0: .even, 1: .even, 2: .narrowWide, 3: .largeLeft, 4: .grid, 7: .widePlusTwo]
        for (name, screen) in [("wide", Self.wide), ("laptop", Self.laptop)] {
            for dark in [false, true] {
                for (count, kind) in kinds {
                    let model = model(desk(count, kind, screen: screen))
                    let editor = editor(model, dark: dark, in: screen)
                    XCTAssertTrue(screen.contains(editor.frame))
                    XCTAssertEqual(outside(editor.contentView!, of: editor.contentView!), [], "\(name) \(count)")
                    XCTAssertFalse(editor.isVisible)
                    try picture(editor, "editor-\(name)-\(count)-\(dark ? "dark" : "light")")
                }
            }
        }
    }

    func testTheEditorDrawsTheSplitLayouts() throws {
        for kind in [LayoutKind.splitRight, .splitLeft] {
            for dark in [false, true] { try picture(editor(model(desk(4, kind)), dark: dark), "editor-\(kind)-\(dark ? "dark" : "light")") }
        }
    }

    func testTheEditorRendersADragAndAFreeLayoutAndRules() throws {
        let dragging = model(desk(4, .grid))
        dragging.put(4, .shelf)
        dragging.act(.assignApp("Notes", to: dragging.tab))
        dragging.act(.addTitleRule("Mail", contains: "Order", to: dragging.tab))
        dragging.name = "Garden plan"
        dragging.setIcon("leaf.fill")
        dragging.drag(1, to: middle(dragging, 1))
        try picture(editor(dragging), "editor-drag-light")
        let free = model(desk(3, .free, screen: Self.laptop))
        try picture(editor(free, dark: true, in: Self.laptop), "editor-free-dark")
        try picture(editor(model(desk(7, .grid))), "editor-grid-7-light")
        try picture(editor(model(desk(7, .rows))), "editor-rows-7-light")
        let small = CGRect(x: 0, y: 0, width: 1024, height: 600)
        try picture(editor(model(desk(3, .thirds, screen: small)), in: small), "editor-small-light")
    }

    private var pressed: NSView?

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, in editor: NSWindow) {
        let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        if type == .leftMouseDown { pressed = editor.contentView!.hitTest(point) }
        switch type {
        case .leftMouseDown: pressed?.mouseDown(with: event)
        case .leftMouseDragged: pressed?.mouseDragged(with: event)
        default: pressed?.mouseUp(with: event)
        }
        settle(0.03)
    }

    private func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = [], in editor: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            editor.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.windowNumber,
                                              context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        settle(0.03)
    }

    func testARuleMovesToAnotherTabAndBackWithUndo() throws {
        var start = desk(2, .halves)
        let other = try XCTUnwrap(start.workspaces.addTab(on: "A", selecting: false))
        try start.perform(.renameTab(other, "Reading"))
        let real = RealDesk(start)
        let model = model(on: real)
        model.pin(1, number: 1)
        XCTAssertEqual(model.otherTabs.map(\.id), [other])
        XCTAssertEqual(model.otherTabs.map(\.name), ["2. Reading"])
        model.move(.window("Notes", number: 1), to: other)
        XCTAssertEqual(real.desk.workspaces.rules.map(\.tab), [other])
        XCTAssertEqual(real.desk.workspaces.windows[1], other)
        XCTAssertEqual(model.rules.map(\.rule), [])
        model.undo()
        XCTAssertEqual(model.rules.map(\.rule), [.window("Notes", number: 1)])
    }

    func testInstalledAppsThatAreNotListedYetAreOfferedToo() {
        let model = model(desk(1))
        XCTAssertTrue(model.otherApps.isEmpty)
        model.installed = [MenuApp(bundleID: "Notes", name: "Notes"), MenuApp(bundleID: "Chess", name: "Chess")]
        XCTAssertEqual(model.otherApps.map(\.bundleID), ["Chess"])
    }

    func testRulesInTheEditorChooseAnArea() throws {
        let real = RealDesk(desk(3, .thirds))
        let model = model(on: real)
        XCTAssertFalse(model.alwaysOpensInThisArea(1))
        model.put(1, .place(.swap(with: 3)))
        XCTAssertEqual(model.preview.places, [[3], [2], [1]])
        model.toggleAlwaysOpensInThisArea(1)
        XCTAssertTrue(model.alwaysOpensHere(1) && model.alwaysOpensInThisArea(1))
        XCTAssertEqual(model.rules.map(\.label), ["Notes, 1st window · Right"])
        XCTAssertEqual(model.preview.places, [[3], [2], [1]])
        model.setArea(1, for: model.rules[0].rule)
        XCTAssertEqual(model.preview.places, [[1], [2], [3]])
        model.add("Music", to: .area(2))
        XCTAssertEqual(model.rules.map(\.label), ["Music, 1st window · Middle", "Notes, 1st window · Left"])
        XCTAssertEqual(model.preview.places, [[1], [2], [3]])
        try picture(editor(model), "editor-areas-light")
        try picture(editor(model, dark: true), "editor-areas-dark")
        model.toggleAlwaysOpensInThisArea(1)
        XCTAssertTrue(model.alwaysOpensHere(1))
        XCTAssertFalse(model.alwaysOpensInThisArea(1))
        XCTAssertEqual(real.desk.workspaces.slots(for: "Music").map(\.area), [2])
    }

    func testRealMouseAndKeyEventsReachTheBoard() {
        let model = model(desk(3))
        let editor = HiddenWindow(contentRect: CGRect(x: 0, y: 0, width: 660, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        let content = NSHostingView(rootView: LayoutEditorView(model: model))
        content.sizingOptions = []
        editor.contentView = content
        content.layoutSubtreeIfNeeded()
        settle()
        let height = editor.contentView!.bounds.height
        func inWindow(_ place: CGPoint) -> CGPoint { CGPoint(x: 16 + place.x, y: height - 170 - place.y) }
        func point(_ slot: Int) -> CGPoint { inWindow(middle(model, slot)) }
        mouse(.leftMouseDown, point(0), in: editor)
        for step in 1...6 {
            let (from, to) = (point(0), point(2))
            mouse(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 6, y: from.y), in: editor)
        }
        XCTAssertEqual(model.drag?.window, 1)
        XCTAssertEqual(model.highlight?.word, "Swap")
        mouse(.leftMouseUp, point(2), in: editor)
        XCTAssertEqual(model.preview.places, [[3], [2], [1]])
        key(123, "\u{F702}", [.shift, .function, .numericPad], in: editor)
        XCTAssertEqual(model.preview.places, [[3], [1], [2]])
        key(123, "\u{F702}", [.option, .function, .numericPad], in: editor)
        XCTAssertEqual(model.preview.places, [[3, 1], [2]])
        key(3, "f", in: editor)
        XCTAssertEqual(model.preview.floating, [1])
        let pinned = model.onCanvas(model.preview.tiles[1].frame)
        model.pin(3, number: 1)
        settle()
        XCTAssertEqual(model.preview.tiles[1].front, 2)
        model.pin(2, number: 1)
        settle()
        XCTAssertNotNil(model.pin(of: 2))
        let (side, width) = (MiniWindow.iconSide(pinned.size), MiniWindow.pinWidth(besideIconIn: pinned.size) ?? 0)
        let rightOfTheIcon = pinned.midX + (side + MiniWindow.pinSpacing) / 2
        XCTAssertLessThan(rightOfTheIcon + width / 2, pinned.maxX)
        let button = inWindow(CGPoint(x: rightOfTheIcon, y: pinned.minY + MiniWindow.barHeight + (pinned.height - MiniWindow.barHeight) / 2 - 9))
        mouse(.leftMouseDown, button, in: editor)
        mouse(.leftMouseUp, button, in: editor)
        XCTAssertNil(model.pin(of: 2))
        model.togglePin(3)

        let line = model.onCanvas(model.preview.borders[0].line)
        mouse(.leftMouseDown, inWindow(CGPoint(x: line.midX, y: 40)), in: editor)
        for x in stride(from: line.midX, through: model.canvas.width / 4, by: -20) { mouse(.leftMouseDragged, inWindow(CGPoint(x: x, y: 40)), in: editor) }
        mouse(.leftMouseDragged, inWindow(CGPoint(x: model.canvas.width * 0.255, y: 40)), in: editor)
        XCTAssertNotNil(model.movingBorder)
        mouse(.leftMouseUp, inWindow(CGPoint(x: model.canvas.width * 0.255, y: 40)), in: editor)
        XCTAssertEqual(model.preview.columns[0], 0.25, accuracy: 0.002)
        XCTAssertNil(model.movingBorder)
        XCTAssertFalse(editor.isVisible)
    }

    func testDrawsTheEditorForTheWebPage() throws {
        let symbols: [(String, String, NSColor)] = [("Calendar", "calendar", .systemRed), ("Lists", "list.bullet", .systemGreen), ("Notes", "note.text", .systemOrange), ("Music", "music.note", .systemPurple)]
        for dark in [false, true] {
            let model = model(desk(4, .largeLeft, screen: Self.laptop))
            model.look = { name in
                let (shownName, symbol, color) = symbols[Self.windows.firstIndex { $0.app == name } ?? 0]
                return (shownName, NSImage(size: NSSize(width: 32, height: 32), flipped: false) { area in
                    color.setFill()
                    NSBezierPath(roundedRect: area, xRadius: 8, yRadius: 8).fill()
                    let mark = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 17, weight: .semibold).applying(.init(paletteColors: [.white])))!
                    mark.draw(in: CGRect(x: area.midX - mark.size.width / 2, y: area.midY - mark.size.height / 2, width: mark.size.width, height: mark.size.height))
                    return true
                })
            }
            for (index, title) in ["Planting calendar", "Seed list", "Soil and sun", "Playlist"].enumerated() { model.setTitle(title, of: WindowID(index + 1)) }
            model.toggleFloating(4)
            model.name = "Garden plan"
            model.setIcon("leaf.fill")
            model.drag(2, to: middle(model, 2))
            try picture(editor(model, dark: dark, in: Self.laptop), "page-editor-\(dark ? "dark" : "light")")
        }
    }

    func testOpeningIsQuick() {
        let desk = desk(7)
        let start = Date()
        let editor = LayoutEditor(model: model(desk)) {}
        editor.place(under: 300, in: Self.wide)
        editor.contentView!.layoutSubtreeIfNeeded()
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
    }
}

private final class HiddenWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
}
