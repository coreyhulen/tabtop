// SPDX-License-Identifier: MIT

import AppKit
import Carbon.HIToolbox
@testable import TileCore
import XCTest
@testable import TabtopUI

final class StripRenderTests: XCTestCase {
    private let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../.build/strip-previews").standardizedFileURL

    private func model(_ count: Int) -> StripModel {
        let apps = ["Mail", "Safari", "Notes", "Preview", "Music"]
        let open = [["Mail"], ["Chrome", "iTerm2", "Obsidian", "Slack", "Claude"], [], ["Blender", "Bambu Studio"], ["Music", "Code"]]
        let items = (0..<count).map { index -> StripModel.Item in
            var tab = index % 5 == 0 ? Tab(name: "My mail") : Tab()
            if index % 5 == 1 { tab.color = .steel }
            if index % 5 == 3 { tab.color = .olive; tab.icon = "cube.fill" }
            let image = NSWorkspace.shared.icon(forFile: "/System/Applications/\(apps[index % 5]).app")
            return StripModel.Item(tab: tab, apps: open[index % 5], image: index % 5 == 2 ? nil : image)
        }
        let other = StripModel.Item(tab: Tab(name: "Other", icon: "tray.full.fill"), apps: ["Blender", "Cursor"], image: nil)
        return StripModel(items: items, entries: (0..<count).map { StripEntry(tabs: $0..<($0 + 1)) }, activeIndex: count == 1 ? 0 : 1, other: count == 1 ? nil : other, showsDesktop: count == 5)
    }

    private func layout(of model: StripModel, width: CGFloat = 1512) -> StripLayout {
        StripLayout(width: width, entries: model.entries, shown: model.shown, hasOther: model.other != nil)
    }

    private func strip(_ model: StripModel, width: CGFloat = 1512) -> StripView {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: width, height: StripLayout.compactHeight))
        view.model = model
        return view
    }

    private func render(_ view: NSView, dark: Bool, to name: String) throws -> NSBitmapImageRep {
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = view.bounds.size
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
        return bitmap
    }

    func testRendersEverySizeInBothAppearances() throws {
        for width in [1512, 2560] {
            for count in [1, 5, 20] {
                for dark in [false, true] {
                    let view = StripView(frame: CGRect(x: 0, y: 0, width: width, height: Int(StripLayout.compactHeight)))
                    view.model = model(count)
                    if count == 5 {
                        let frame = layout(of: view.model, width: CGFloat(width)).entry(3)
                        let close = TabLook(width: frame.width).closeButton(in: frame)
                        view.hoverPoint = CGPoint(x: close.midX, y: close.midY)
                    }
                    let bitmap = try render(view, dark: dark, to: "\(width)-\(count)-\(dark ? "dark" : "light")")
                    let layout = layout(of: view.model, width: CGFloat(width))
                    let active = layout.entry(view.model.activeIndex!)
                    let inside = try XCTUnwrap(bitmap.colorAt(x: Int(active.minX + 6) * 2, y: Int(active.midY) * 2))
                    let outside = try XCTUnwrap(bitmap.colorAt(x: Int(layout.settingsArea.minX) * 2, y: 4))
                    XCTAssertGreaterThan(abs(inside.brightnessComponent - outside.brightnessComponent), 0.05)
                }
            }
        }
    }

    private func grouped(_ count: Int, named: Bool = true, active: Int = 0, firstName: String = "Work") -> StripModel {
        var workspaces = Workspaces(displays: ["A"])
        while workspaces.strips[0].tabs.count < count { workspaces.addTab() }
        let tabs = workspaces.strips[0].tabs.map(\.id)
        for (range, name, icon) in [(0..<2, firstName, "🧭"), (2..<count - 2, "Client projects", "🔥")] {
            let group = workspaces.addToNewGroup(tabs[range.lowerBound])!
            for tab in range.dropFirst() { workspaces.add(tabs[tab], to: group) }
            workspaces.setGroupIcon(icon, for: group)
            if named { workspaces.renameGroup(group, to: name) }
        }
        workspaces.select(tabs[active])
        let looks = Dictionary(uniqueKeysWithValues: zip(tabs, model(count).items))
        var model = StripModel(workspaces.strips[0], in: workspaces) { tab in
            var tab = tab
            guard let look = looks[tab.id] else { return StripModel.Item(tab: tab, apps: [], image: nil) }
            tab.color = look.tab.color
            tab.icon = look.tab.icon
            return StripModel.Item(tab: tab, apps: look.apps, image: look.image)
        }
        model.other = self.model(count).other
        return model
    }

    private func top(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: StripLayout.rowHeight / 2) }
    private func bottom(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: StripLayout.rowHeight * 1.5) }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, in view: NSView, clicks: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    private func drag(_ view: StripView, from start: CGPoint, to end: CGPoint) throws {
        view.mouseDown(with: try mouse(.leftMouseDown, start, in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, end, in: view))
    }

    private func release(_ view: StripView, at point: CGPoint) throws { view.mouseUp(with: try mouse(.leftMouseUp, point, in: view)) }

    private func hold(_ time: TimeInterval) {
        let held = expectation(description: "hold")
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { held.fulfill() }
        wait(for: [held], timeout: time + 2)
    }

    func testGroupsRender() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (count, named, active) in [(8, true, 0), (8, true, 3), (8, true, 7), (8, false, 0), (8, false, 3), (24, true, 5)] {
                let view = strip(grouped(count, named: named, active: active))
                let name = "group-\(count)-\(named ? "named" : "unnamed")-\(active)-\(look)"
                _ = try render(view, dark: dark, to: name)
                guard count == 8, named, active == 0 else { continue }
                view.model.dropTarget = .tab(view.model.items[3].tab.id)
                _ = try render(view, dark: dark, to: "group-drop-\(look)")
                view.model.dropTarget = nil
                let layout = layout(of: view.model)
                try drag(view, from: top(layout.entry(0).midX), to: top(layout.entry(0).midX + 90))
                _ = try render(view, dark: dark, to: "group-dragged-\(look)")
            }
        }
    }

    func testDraggingATabToAnotherGroup() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            let view = strip(grouped(8))
            let layout = layout(of: view.model)
            var drops: [TabDrag.Target] = []
            view.onAction = { if case .drop(_, let target) = $0 { drops.append(target) } }
            let start = bottom(layout.slot(0).midX)
            let over = top(layout.entry(1).midX)
            let other = view.model.entries[1].group!.id

            try drag(view, from: start, to: over)
            _ = try render(view, dark: dark, to: "tab-over-group-\(look)")
            try release(view, at: over)
            XCTAssertEqual(drops.last, .join(other))

            try drag(view, from: start, to: over)
            hold(WindowDrag.hoverPeriod + 0.15)
            _ = try render(view, dark: dark, to: "tab-peeking-\(look)")
            let peeking = StripLayout(width: 1512, entries: view.model.entries, shown: other, hasOther: true)
            let place = bottom(peeking.slot(1).midX)
            view.mouseDragged(with: try mouse(.leftMouseDragged, place, in: view))
            _ = try render(view, dark: dark, to: "tab-inside-group-\(look)")
            try release(view, at: place)
            guard case .spot(let spot) = drops.last else { return XCTFail("The tab got no place") }
            XCTAssertEqual(spot.group, other)
            XCTAssertEqual(view.middle(of: view.model.items[0].tab.id), layout.slot(0).midX)

            try drag(view, from: start, to: top(layout.topPlus.midX))
            _ = try render(view, dark: dark, to: "tab-leaving-group-\(look)")
            try release(view, at: top(layout.topPlus.midX))
            XCTAssertEqual(drops.last, .spot(TabSpot(index: 7)))

            let loose = top(layout.entry(2).midX)
            try drag(view, from: loose, to: top(layout.entry(1).minX + 2))
            _ = try render(view, dark: dark, to: "tab-along-top-\(look)")
            try release(view, at: top(layout.entry(1).minX + 2))
            XCTAssertEqual(drops.last, .spot(TabSpot(index: 2)))

            try drag(view, from: loose, to: bottom(layout.slot(1).maxX + 60))
            _ = try render(view, dark: dark, to: "tab-into-second-row-\(look)")
            try release(view, at: bottom(layout.slot(1).maxX + 60))
            XCTAssertEqual(drops.last, .spot(TabSpot(index: 2, group: view.model.shown)))
            XCTAssertEqual(drops.count, 5)
        }
    }

    func testAWindowHeldOverAGroupShowsItsTabs() throws {
        for dark in [false, true] {
            var model = grouped(8)
            model.shown = model.entries[1].group!.id
            model.dropTarget = .newTab("A", at: TabSpot(index: 3, group: model.shown))
            let bitmap = try render(strip(model), dark: dark, to: "window-peeking-\(dark ? "dark" : "light")")
            XCTAssertGreaterThan(bitmap.pixelsHigh, 0)
        }
    }

    func testLongGroupNamesRender() throws {
        for dark in [false, true] {
            for name in ["Tabtop Development", String(repeating: "Tabtop Development ", count: 15)] {
                _ = try render(strip(grouped(8, firstName: name)), dark: dark, to: "group-name-\(name.count > 20 ? "very-long" : "long")-\(dark ? "dark" : "light")")
            }
        }
    }

    func testALineInTheGroupsColorJoinsItToItsTabs() throws {
        for dark in [false, true] {
            for selected in [0, 3] {
                let view = strip(grouped(8, active: selected))
                let bitmap = try render(view, dark: dark, to: "group-line-\(selected)-\(dark ? "dark" : "light")")
                let layout = layout(of: view.model)
                func color(_ x: CGFloat, _ y: CGFloat) throws -> RGB { try XCTUnwrap(RGB(try XCTUnwrap(bitmap.colorAt(x: Int(x * 2), y: Int(y * 2))))) }
                func isNear(_ a: RGB, _ b: RGB) -> Bool { max(abs(a.red - b.red), abs(a.green - b.green), abs(a.blue - b.blue)) < 0.08 }
                let row = try XCTUnwrap(bitmap.colorAt(x: 1700, y: Int(StripLayout.rowHeight + 12) * 2))
                let shownIndex = try XCTUnwrap(view.model.entries.firstIndex { $0.group?.id == view.model.shown })
                let line = try XCTUnwrap(RGB(try XCTUnwrap(view.model.entries[shownIndex].group?.color).visible(on: row)))
                let y = StripLayout.rowHeight - 1
                for index in 0..<2 {
                    let chip = layout.entry(index)
                    let place = "chip \(index), selected \(shownIndex), dark \(dark)"
                    if index != shownIndex {
                        let own = try XCTUnwrap(view.model.entries[index].group?.color)
                        let bar = try XCTUnwrap(bitmap.colorAt(x: 1700, y: 20))
                        XCTAssertTrue(isNear(try color(chip.midX, y), try XCTUnwrap(RGB(own.visible(on: bar)))), "below \(place)")
                        XCTAssertTrue(isNear(try color(chip.minX + 4, y), line), "beside the line below \(place)")
                    }
                    XCTAssertEqual(isNear(try color(chip.midX, chip.minY + 1), line), index == shownIndex, "top of \(place)")
                }
                XCTAssertTrue(isNear(try color(4, y), line))
                XCTAssertTrue(isNear(try color(1500, y), line))
            }
        }
    }

    func testBuiltInColorsRender() throws {
        let icons = ["🌲", "🐺", "🌊", "🔥", "🧭", "🌵", "🌙", "🚀", "🐻", "🔧"]
        for named in [true, false] { for dark in [false, true] {
            var workspaces = Workspaces(displays: ["A"])
            while workspaces.strips[0].tabs.count <= TabColor.allCases.count { workspaces.addTab() }
            let tabs = workspaces.strips[0].tabs.map(\.id)
            for (index, color) in TabColor.allCases.enumerated() {
                let group = try XCTUnwrap(workspaces.addToNewGroup(tabs[index]))
                workspaces.setGroupColor(color, for: group)
                workspaces.setGroupIcon(icons[index], for: group)
                if named { workspaces.renameGroup(group, to: color.name.capitalized) }
            }
            workspaces.select(tabs[0])
            let view = strip(StripModel(workspaces.strips[0], in: workspaces) { .init(tab: $0, apps: ["Notes"], image: nil) })
            _ = try render(view, dark: dark, to: "colors-\(named ? "named" : "unnamed")-\(dark ? "dark" : "light")")
        } }
    }

    func testAGroupsColorIsOnlyALineAndNoneShowsNoColor() throws {
        for dark in [false, true] {
            for named in [true, false] {
                let view = strip(grouped(8, named: named))
                let color = try XCTUnwrap(view.model.entries[1].group?.color)
                let chip = layout(of: view.model).entry(1)
                func colors(_ name: String) throws -> (behind: NSColor, line: NSColor) {
                    let bitmap = try render(view, dark: dark, to: "group-\(name)-\(named ? "named" : "unnamed")-\(dark ? "dark" : "light")")
                    func at(_ x: CGFloat, _ y: CGFloat) throws -> NSColor { try XCTUnwrap(bitmap.colorAt(x: Int(x * 2), y: Int(y * 2))) }
                    return (try at(chip.minX + 6, chip.midY), try at(chip.midX, chip.maxY - 1))
                }
                let colored = try colors("color")
                let bar = colored.behind
                XCTAssertEqual(RGB(colored.line)?.hex, RGB(color.visible(on: bar))?.hex)
                let entries = view.model.entries
                var plain = Workspaces(displays: ["A"])
                while plain.strips[0].tabs.count < 8 { plain.addTab() }
                view.model.entries = entries.map { entry in
                    guard entry.group != nil else { return entry }
                    let group = plain.addToNewGroup(plain.strips[0].tabs[entry.tabs.lowerBound].id)!
                    plain.setGroupColor(nil, for: group)
                    plain.renameGroup(group, to: entry.group!.name)
                    return StripEntry(group: plain.group(group), tabs: entry.tabs)
                }
                view.model.shown = view.model.entries[0].group?.id
                let none = try colors("none")
                XCTAssertEqual(RGB(none.behind)?.hex, RGB(bar)?.hex)
                let line = try XCTUnwrap(RGB(none.line))
                XCTAssertLessThan(max(line.red, line.green, line.blue) - min(line.red, line.green, line.blue), 0.1)
            }
        }
    }

    func testCustomGroupColorsOutlineTheSelectedGroup() throws {
        for dark in [false, true] {
            for hex in ["#FFFFFF", "#101010", "#FF7A00"] {
                var workspaces = Workspaces(displays: ["A"])
                workspaces.addTab()
                workspaces.addTab()
                let group = try XCTUnwrap(workspaces.addToNewGroup(workspaces.strips[0].tabs[1].id))
                workspaces.setGroupColor(TabColor(custom: try XCTUnwrap(RGB(hex: hex))), for: group)
                workspaces.setGroupIcon("star.fill", for: group)
                workspaces.renameGroup(group, to: "Work")
                workspaces.select(workspaces.members(of: group)[0])
                let view = strip(StripModel(workspaces.strips[0], in: workspaces) { .init(tab: $0, apps: ["Notes"], image: nil) })
                let bitmap = try render(view, dark: dark, to: "group-custom-\(hex.dropFirst())-\(dark ? "dark" : "light")")
                let chip = layout(of: view.model).entry(1)
                func color(_ x: CGFloat, _ y: CGFloat) throws -> RGB { try XCTUnwrap(RGB(try XCTUnwrap(bitmap.colorAt(x: Int(x * 2), y: Int(y * 2))))) }
                let line = try color(chip.midX, chip.minY + 1)
                XCTAssertGreaterThan(line.contrast(with: try color(900, 38)), 1.8, "\(hex) on the second row, dark \(dark)")
                XCTAssertGreaterThan(line.contrast(with: try color(900, 4)), 1.4, "\(hex) on the top row, dark \(dark)")
            }
        }
    }

    func testGapsBetweenTabsRender() throws {
        for dark in [false, true] {
            for (name, active, spot) in [("top", 7, 7), ("group", 3, 3), ("end", 3, 6)] {
                let view = strip(grouped(8, active: active))
                view.model.dropTarget = .newTab("A", at: TabSpot(index: spot, group: name == "top" ? nil : view.model.shown))
                _ = try render(view, dark: dark, to: "gap-\(name)-\(dark ? "dark" : "light")")
            }
        }
    }

    func testClickingAGroupOnceOrTwiceActsOnceAndDraggingMovesIt() throws {
        let view = strip(grouped(8))
        let layout = layout(of: view.model)
        var actions: [String] = []
        view.onAction = { action in
            switch action {
            case .clickGroup(let group): actions.append("click \(layout.index(of: group)!)")
            case .moveGroup(_, let index): actions.append("move \(index)")
            case .drop(_, .spot(let spot)): actions.append("place \(spot.index) \(spot.group == view.model.shown)")
            case .groupMenu: actions.append("group menu")
            case .emptyMenu(let group, _): actions.append("empty menu \(group == nil ? "on top" : "below")")
            case .newTab(let group): actions.append("new tab \(group == nil ? "on top" : "below")")
            case .select(let id): actions.append("select \(view.model.items.firstIndex { $0.tab.id == id }!)")
            default: actions.append("other")
            }
        }
        func click(_ point: CGPoint, clicks: Int = 1) throws {
            view.mouseDown(with: try mouse(.leftMouseDown, point, in: view, clicks: clicks))
            view.mouseUp(with: try mouse(.leftMouseUp, point, in: view, clicks: clicks))
        }
        try click(top(layout.entry(0).midX))
        try click(top(layout.entry(0).midX), clicks: 2)
        try click(top(layout.entry(2).minX + 40))
        view.rightMouseDown(with: try mouse(.rightMouseDown, top(layout.entry(0).midX), in: view))
        view.rightMouseDown(with: try mouse(.rightMouseDown, top(1000), in: view))
        view.rightMouseDown(with: try mouse(.rightMouseDown, bottom(1000), in: view))
        try drag(view, from: top(layout.entry(0).midX), to: top(layout.entry(1).maxX))
        try release(view, at: top(layout.entry(1).maxX))
        try drag(view, from: bottom(layout.slot(0).midX), to: bottom(layout.slot(1).midX))
        try release(view, at: bottom(layout.slot(1).midX))
        try click(bottom(layout.plus!.midX))
        try click(top(layout.topPlus.midX))
        XCTAssertEqual(actions, ["click 0", "select 6", "group menu", "empty menu on top", "empty menu below", "move 1", "select 0", "place 1 true", "new tab below", "new tab on top"])
    }

    func testOtherActiveRenders() throws {
        for dark in [false, true] {
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
            view.model = grouped(8, active: 3)
            view.model.activeIndex = nil
            view.model.isOtherActive = true
            _ = try render(view, dark: dark, to: "other-active-\(dark ? "dark" : "light")")
        }
    }

    func testDropTargetsAndPreviewRender() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (name, count) in [("tab", 5), ("tab", 20), ("plus", 5), ("other", 5)] {
                let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                view.model = model(count)
                view.model.showsDesktop = false
                view.model.dropTarget = name == "plus" ? .newTab("A", at: TabSpot(index: count)) : .tab(name == "other" ? view.model.other!.tab.id : view.model.items[3].tab.id)
                _ = try render(view, dark: dark, to: "drop-\(name)-\(count)-\(look)")
            }
            _ = try render(DockPreviewView(frame: CGRect(x: 0, y: 0, width: 400, height: 260)), dark: dark, to: "dock-\(look)")
        }
    }

    func testRightClickingOtherDoesNothing() throws {
        let view = strip(model(5))
        var actions = 0
        view.onAction = { _ in actions += 1 }
        let layout = layout(of: view.model)
        view.rightMouseDown(with: try mouse(.rightMouseDown, top(layout.other!.midX), in: view))
        XCTAssertEqual(actions, 0)
        view.rightMouseDown(with: try mouse(.rightMouseDown, top(layout.entry(0).midX), in: view))
        XCTAssertEqual(actions, 1)
    }

    func testTipsListEveryApp() {
        XCTAssertEqual(model(2).items[1].tip, "Chrome / iTerm2 / Obsidian / Slack / Claude")
        XCTAssertEqual(model(2).items[0].tip, "My mail: Mail")
        XCTAssertEqual(model(2).other?.tip, "Other: Blender / Cursor")
    }

    func testRedrawIsFast() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SKIP_SPEED_TESTS"] != nil, "This run slows everything down.")
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 2560, height: Int(StripLayout.compactHeight)))
        view.model = grouped(24, active: 5)
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let start = Date()
        for _ in 0..<50 { view.cacheDisplay(in: view.bounds, to: bitmap) }
        let each = Date().timeIntervalSince(start) / 50 * 1000
        print("Strip redraw: \(String(format: "%.2f", each)) ms")
        XCTAssertLessThan(each, 16)
    }
}

final class ShortcutTests: XCTestCase {
    func testEveryStandardShortcutIsUniqueAndRegisters() {
        let keys = HotKeys { _, _ in }
        keys.register(Shortcuts())
        XCTAssertEqual(Set(Shortcuts().all.map(\.shortcut)).count, 39)
        XCTAssertEqual(keys.failed, [])
        let shared = Set(Shortcuts().all.map(\.shortcut)).intersection(HotKeys.usedByMacOS())
        print("Shortcuts macOS also uses: \(shared.map(\.label)) of \(HotKeys.usedByMacOS().count) known")
    }

    func testModifierChangesCanBeReadWithoutWatchingTheKeyboard() {
        let (first, second) = (HotKeys.modifierTimeline(), HotKeys.modifierTimeline())
        XCTAssertLessThanOrEqual(first.lastChange, GetCurrentEventTime())
        XCTAssertGreaterThanOrEqual(second.changes, first.changes)
    }
}

final class AppPickerTests: XCTestCase {
    func testMatchesNamesThatStartWithTheTextFirst() {
        let apps = ["Calculator", "Calendar", "Local"].map {
            InstalledApp(url: URL(fileURLWithPath: "/\($0)"), name: $0, bundleID: $0)
        }
        XCTAssertEqual(InstalledApp.matching("cal", in: apps).map(\.name), ["Calculator", "Calendar", "Local"])
        XCTAssertEqual(InstalledApp.matching(" cale ", in: apps).map(\.name), ["Calendar"])
        XCTAssertEqual(InstalledApp.matching("", in: apps).count, 3)
    }
}

final class TabMenuTests: XCTestCase {
    private func desk(_ kind: LayoutKind = .even, windows: Int = 0) -> Desk {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        var desk = Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()])
        let tab = desk.workspaces.strips[0].activeID
        desk.setLayout(kind, of: tab)
        for id in 0..<windows {
            let info = WindowInfo(id: UInt32(id + 1), pid: 7, bundleID: "vm", frame: CGRect(x: 100, y: 100, width: 300, height: 300))
            _ = desk.observe([info], arrival: .opened, versions: [:], now: 0)
            desk.moveByHand(info.id, to: tab)
        }
        _ = desk.plan(focusing: false, now: 0)
        return desk
    }

    private func menu(_ desk: Desk? = nil, editLayout: @escaping () -> Void = {}, onRead: @escaping () -> Void = {}, act: @escaping (Action) -> Void = { _ in }) -> NSMenu {
        let desk = desk ?? self.desk()
        let tab = desk.workspaces.strips[0].tabs[0]
        let windows = MenuWindow.labels(desk.workspaces.windows(in: tab.id).map { ($0, "Parallels", $0 == 1 ? "macOS VM" : nil) })
        return TabMenuBuilder(desk: desk, tab: tab, displayNames: [("A", "Display")],
                              windows: { onRead(); return windows }, act: act,
                              editLayout: editLayout, newGroup: { act(.newGroup(tab.id)) }).build()
    }

    private func press(_ item: NSMenuItem?) { _ = item?.target?.perform(item!.action) }

    func testTheBarMenuHoldsNewTabNewTabGroupAndSettings() {
        var actions: [Action] = []
        var pressed: [String] = []
        let menu = BarMenuBuilder(newTab: .newTab(on: "A"), act: { actions.append($0) }, newGroup: { pressed.append("group") }, openSettings: { pressed.append("settings") }).build()
        XCTAssertEqual(menu.items.map(\.title), ["New Tab", "New Tab Group", "Settings…"])
        XCTAssertTrue(menu.items.allSatisfy(\.isEnabled))
        menu.items.forEach(press)
        XCTAssertEqual(actions, [.newTab(on: "A")])
        XCTAssertEqual(pressed, ["group", "settings"])
    }

    func testGroupMenus() {
        var desk = desk()
        let tab = desk.workspaces.strips[0].tabs[0].id
        XCTAssertNil(menu(desk).item(withTitle: "Remove from Group"))
        XCTAssertNil(menu(desk).item(withTitle: "Add Tab to Group"))
        press(menu(desk, act: { _ = try? desk.perform($0) }).item(withTitle: "Add Tab to New Group"))
        let group = desk.workspaces.group(of: tab)!
        XCTAssertNotNil(menu(desk).item(withTitle: "Remove from Group"))
        func groupMenu(_ displays: Int) -> NSMenu {
            GroupMenuBuilder(workspaces: desk.workspaces, group: group, displayNames: (0..<displays).map { ("\($0)", "D\($0)") },
                             act: { _ = try? desk.perform($0) }, rename: {}, pickColor: {}, pickIcon: {}).build()
        }
        XCTAssertNil(groupMenu(1).item(withTitle: "Move Group to Display"))
        XCTAssertNotNil(groupMenu(2).item(withTitle: "Move Group to Display"))
        press(groupMenu(1).item(withTitle: "New Tab in Group"))
        XCTAssertEqual(desk.workspaces.members(of: group.id).count, 2)
        XCTAssertEqual(GroupMenuBuilder.title(of: group, in: desk.workspaces), "Unnamed (2 tabs)")
        press(groupMenu(1).item(withTitle: "Ungroup"))
        XCTAssertNil(desk.workspaces.group(of: tab))
    }

    func testTheMenuHoldsOnlyTheEditorBringToFrontAndTheGroupItemsThatApply() throws {
        var edited = 0
        var desk = desk(windows: 2)
        let alone = menu(desk, editLayout: { edited += 1 })
        XCTAssertEqual(alone.items.map(\.title), ["Edit Layout…", "Bring to Front", "", "Add Tab to New Group"])
        press(alone.items[0])
        XCTAssertEqual(edited, 1)
        let first = desk.workspaces.strips[0].tabs[0].id
        try desk.perform(.newGroup(first))
        XCTAssertEqual(menu(desk).items.map(\.title), ["Edit Layout…", "Bring to Front", "", "Add Tab to New Group", "Remove from Group"])
        let other = desk.workspaces.addTab(on: "A")!
        try desk.perform(.newGroup(other))
        XCTAssertEqual(menu(desk).items.map(\.title), ["Edit Layout…", "Bring to Front", "", "Add Tab to New Group", "Add Tab to Group", "Remove from Group"])
        try desk.perform(.leaveGroup(first))
        try desk.perform(.closeGroup(try XCTUnwrap(desk.workspaces.group(of: other)?.id)))
        XCTAssertEqual(menu(desk).items.map(\.title), ["Edit Layout…", "Bring to Front", "", "Add Tab to New Group"])
    }

    func testTitlesAreReadOnlyWhenTheirMenuOpens() {
        var desk = desk(windows: 2)
        var reads = 0
        let menu = menu(desk, onRead: { reads += 1 }, act: { _ = try? desk.perform($0) })
        let front = menu.item(withTitle: "Bring to Front")!
        XCTAssertEqual(reads, 0)
        XCTAssertTrue(front.isEnabled)
        front.submenu!.delegate!.menuNeedsUpdate!(front.submenu!)
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(front.submenu!.items.map(\.title), ["Parallels 1: macOS VM", "Parallels 2"])
        press(front.submenu!.items[0])
        XCTAssertEqual(desk.workspaces.recent.first, 1)
        XCTAssertEqual(self.menu().item(withTitle: "Bring to Front")?.isEnabled, false)
    }

    func testEveryTabIconExists() {
        for icon in IconCatalog.common {
            XCTAssertNotNil(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil), icon.symbol)
        }
    }
}
