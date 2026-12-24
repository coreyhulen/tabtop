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
        return StripModel(items: items, activeIndex: count == 1 ? 0 : 1, other: count == 1 ? nil : other, showsDesktop: count == 5)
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
                        let layout = StripLayout(width: CGFloat(width), count: count, hasOther: true)
                        view.hoverPoint = CGPoint(x: layout.closeButton(3).midX, y: layout.closeButton(3).midY)
                    }
                    let bitmap = try render(view, dark: dark, to: "\(width)-\(count)-\(dark ? "dark" : "light")")
                    let layout = StripLayout(width: CGFloat(width), count: count, hasOther: count > 1)
                    let active = layout.tab(view.model.activeIndex!)
                    let inside = try XCTUnwrap(bitmap.colorAt(x: Int(active.minX + 6) * 2, y: Int(active.midY) * 2))
                    let outside = try XCTUnwrap(bitmap.colorAt(x: Int(layout.settingsArea.minX) * 2, y: 4))
                    XCTAssertGreaterThan(abs(inside.brightnessComponent - outside.brightnessComponent), 0.05)
                }
            }
        }
    }

    private func grouped(_ count: Int, named: Bool, collapsed: Bool, secondName: String = "Client projects") -> StripModel {
        var workspaces = Workspaces(displays: ["A"])
        workspaces.settings.autoCollapsesGroups = false
        while workspaces.strips[0].tabs.count < count { workspaces.addTab() }
        let tabs = workspaces.strips[0].tabs.map(\.id)
        for (range, name, icon) in [(1..<3, "Work", "🧭"), (4..<min(count, 8), secondName, "🔥")] where range.count > 0 {
            let group = workspaces.addToNewGroup(tabs[range.lowerBound])!
            for tab in range.dropFirst() { workspaces.add(tabs[tab], to: group) }
            workspaces.setGroupIcon(icon, for: group)
            if named { workspaces.renameGroup(group, to: name) }
        }
        workspaces.select(tabs[1])
        if collapsed { workspaces.setCollapsed(true, workspaces.group(of: tabs[4])!.id) }
        var model = model(count)
        model.groups = workspaces.stripGroups(on: "A")
        model.items = zip(model.items, workspaces.strips[0].tabs).map { item, tab in
            var tab = tab
            tab.color = item.tab.color
            tab.icon = item.tab.icon
            return StripModel.Item(tab: tab, apps: item.apps, image: item.image)
        }
        model.showsDesktop = false
        return model
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, clicks: Int = 1) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 12), modifierFlags: [], timestamp: 0,
                                         windowNumber: 0, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    private func collapseFirstGroup(_ view: StripView) {
        view.model.groups = view.model.groups.enumerated().map { index, group in
            var look = group.group
            if index == 0 { look.isCollapsed = true }
            return StripGroup(group: look, first: group.first, count: group.count)
        }
    }

    func testTabsStayUnderThePointerWhileAClickCollapsesAGroup() throws {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: 26))
        view.model = grouped(6, named: true, collapsed: false)
        let layout = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
        var selected: [TabID] = []
        var others = 0
        view.onAction = { [unowned self] action in
            guard case .select(let id) = action else { others += 1; return }
            selected.append(id)
            self.collapseFirstGroup(view)
        }
        let clicked = view.model.items[3].tab.id
        let x = layout.tab(3).minX + 30
        for _ in 0..<2 {
            view.mouseDown(with: try mouse(.leftMouseDown, x))
            view.mouseUp(with: try mouse(.leftMouseUp, x))
        }
        XCTAssertEqual(selected, [clicked, clicked])

        view.mouseDown(with: try mouse(.leftMouseDown, layout.chip(0).midX))
        view.mouseUp(with: try mouse(.leftMouseUp, layout.chip(0).midX))
        XCTAssertEqual(others, 1)

        let folded = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
        XCTAssertTrue(view.model.groups[0].group.isCollapsed)
        view.mouseDown(with: try mouse(.leftMouseDown, folded.tab(4).minX + 30))
        XCTAssertEqual(selected.last, view.model.items[4].tab.id)
    }

    func testAGroupHeldOpenCollapsesAfterTheClick() throws {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: 26))
        view.model = grouped(6, named: true, collapsed: false)
        let open = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
        var selected: [TabID] = []
        view.onAction = { [unowned self] action in
            guard case .select(let id) = action else { return }
            selected.append(id)
            self.collapseFirstGroup(view)
        }
        view.mouseDown(with: try mouse(.leftMouseDown, open.tab(3).minX + 30))
        view.releaseGroups()
        view.mouseUp(with: try mouse(.leftMouseUp, open.tab(3).minX + 30))
        let waited = expectation(description: "double-click time")
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval + 0.1) { waited.fulfill() }
        wait(for: [waited], timeout: NSEvent.doubleClickInterval + 2)
        let folded = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
        view.mouseDown(with: try mouse(.leftMouseDown, folded.tab(4).minX + 30))
        XCTAssertEqual(selected.last, view.model.items[4].tab.id)
    }

    func testGroupsRender() throws {
        for dark in [false, true] {
            for (count, named, collapsed) in [(6, true, false), (6, false, false), (6, true, true), (6, false, true), (20, true, false), (20, true, true)] {
                let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                view.model = grouped(count, named: named, collapsed: collapsed)
                let name = "group-\(count)-\(named ? "named" : "unnamed")-\(collapsed ? "closed" : "open")-\(dark ? "dark" : "light")"
                _ = try render(view, dark: dark, to: name)
                guard count == 6, named else { continue }
                if collapsed {
                    view.model.dropTarget = .tab(view.model.items[4].tab.id)
                    _ = try render(view, dark: dark, to: "group-drop-\(dark ? "dark" : "light")")
                } else {
                    let layout = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
                    view.mouseDown(with: try mouse(.leftMouseDown, layout.chip(0).midX))
                    view.mouseDragged(with: try mouse(.leftMouseDragged, layout.chip(0).midX + 330))
                    _ = try render(view, dark: dark, to: "group-dragged-\(dark ? "dark" : "light")")
                }
            }
        }
    }

    func testHoldingATabOverAFoldedGroupOpensItAndPlacesTheTabInside() throws {
        for dark in [false, true] {
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: 26))
            view.model = grouped(6, named: true, collapsed: true)
            view.model.activeIndex = 3
            let group = view.model.groups[1].group.id
            var placed: [TabSpot] = []
            view.onAction = { if case .place(_, let spot) = $0 { placed.append(spot) } }
            let folded = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
            let start = folded.tab(3).midX
            let over = folded.chip(1).midX
            func hold(_ time: TimeInterval) {
                let held = expectation(description: "hold")
                DispatchQueue.main.asyncAfter(deadline: .now() + time) { held.fulfill() }
                wait(for: [held], timeout: time + 2)
            }

            view.mouseDown(with: try mouse(.leftMouseDown, start))
            view.mouseDragged(with: try mouse(.leftMouseDragged, over))
            _ = try render(view, dark: dark, to: "tab-over-folded-group-\(dark ? "dark" : "light")")
            view.mouseUp(with: try mouse(.leftMouseUp, over))
            XCTAssertEqual(placed.last, TabSpot(index: 3))

            view.mouseDown(with: try mouse(.leftMouseDown, start))
            view.mouseDragged(with: try mouse(.leftMouseDragged, over))
            hold(WindowDrag.hoverPeriod + 0.15)
            _ = try render(view, dark: dark, to: "tab-opened-group-\(dark ? "dark" : "light")")
            let open = StripLayout(width: 1512, count: 6, groups: view.model.groups.map(\.expanded), hasOther: true)
            view.mouseDragged(with: try mouse(.leftMouseDragged, open.tab(4).midX))
            _ = try render(view, dark: dark, to: "tab-inside-opened-group-\(dark ? "dark" : "light")")
            view.mouseUp(with: try mouse(.leftMouseUp, open.tab(4).midX))
            XCTAssertEqual(placed.last, TabSpot(index: 4, group: group))

            hold(NSEvent.doubleClickInterval + 0.1)
            view.mouseDown(with: try mouse(.leftMouseDown, folded.chip(1).midX))
            XCTAssertEqual(view.middle(of: view.model.items[4].tab.id), view.bounds.midX)
        }
    }

    func testLongGroupNamesRender() throws {
        for dark in [false, true] {
            for (count, name) in [(6, "Tabtop Development"), (20, "Tabtop Development"), (20, String(repeating: "Tabtop Development ", count: 9))] {
                for collapsed in [false, true] {
                    let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                    view.model = grouped(count, named: true, collapsed: collapsed, secondName: name)
                    let length = name.count > 20 ? "very-long" : "long"
                    _ = try render(view, dark: dark, to: "group-name-\(length)-\(count)-\(collapsed ? "closed" : "open")-\(dark ? "dark" : "light")")
                }
            }
        }
    }

    func testAClosedGroupLooksTheSameWithAnyNumberOfTabs() throws {
        for dark in [false, true] {
            for named in [false, true] {
                var chips: [[NSColor?]] = []
                for count in [2, 3] {
                    let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                    view.model = grouped(6, named: named, collapsed: false)
                    var look = view.model.groups[0].group
                    look.isCollapsed = true
                    view.model.groups = [StripGroup(group: look, first: 1, count: count)]
                    let bitmap = try render(view, dark: dark, to: "group-closed-\(count)-tabs-\(named ? "named" : "unnamed")-\(dark ? "dark" : "light")")
                    let chip = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true).chip(0)
                    let origin = Int(chip.minX * 2)
                    chips.append((0..<Int(chip.width * 2)).flatMap { x in
                        (Int(chip.minY * 2)..<Int(chip.maxY * 2)).map { bitmap.colorAt(x: origin + x, y: $0) }
                    })
                }
                XCTAssertEqual(chips[0], chips[1], "named \(named), dark \(dark)")
            }
        }
    }

    func testGroupLineRunsUnderItsTabsAndAroundTheSelectedOne() throws {
        for dark in [false, true] {
            for selected in 0..<4 {
                let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                view.model = grouped(6, named: true, collapsed: false)
                view.model.activeIndex = selected
                let bitmap = try render(view, dark: dark, to: "group-selected-\(selected)-\(dark ? "dark" : "light")")
                let layout = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
                let bar = try XCTUnwrap(bitmap.colorAt(x: 72, y: 2))
                let line = try XCTUnwrap(RGB(view.model.groups[0].group.color.visible(on: bar)))
                func isGroupColor(_ x: CGFloat, _ y: CGFloat) throws -> Bool {
                    let found = try XCTUnwrap(RGB(try XCTUnwrap(bitmap.colorAt(x: Int(x * 2), y: Int(y * 2)))))
                    return max(abs(found.red - line.red), abs(found.green - line.green), abs(found.blue - line.blue)) < 0.08
                }
                for index in 0..<4 {
                    let tab = layout.tab(index)
                    let isGrouped = view.model.groups[0].tabs.contains(index)
                    let isOutlined = isGrouped && index == selected
                    let place = "tab \(index), selected \(selected), dark \(dark)"
                    XCTAssertEqual(try isGroupColor(tab.midX, tab.minY + 1), isOutlined, "top of \(place)")
                    XCTAssertEqual(try isGroupColor(tab.minX + 1, tab.midY), isOutlined, "left of \(place)")
                    XCTAssertEqual(try isGroupColor(tab.maxX - 1, tab.midY), isOutlined, "right of \(place)")
                    if index != 1, index != 3 {
                        XCTAssertEqual(try isGroupColor(tab.midX, tab.maxY - 1), isGrouped && !isOutlined, "bottom of \(place)")
                    }
                }
            }
        }
    }

    func testBuiltInColorsRender() throws {
        let icons = ["🌲", "🐺", "🌊", "🔥", "🧭", "🌵", "🌙", "🚀", "🐻", "🔧"]
        for named in [true, false] { for collapsed in [false, true] { for dark in [false, true] {
            var workspaces = Workspaces(displays: ["A"])
            workspaces.settings.autoCollapsesGroups = false
            while workspaces.strips[0].tabs.count <= TabColor.allCases.count { workspaces.addTab() }
            let tabs = workspaces.strips[0].tabs.map(\.id)
            for (index, color) in TabColor.allCases.enumerated() {
                let group = try XCTUnwrap(workspaces.addToNewGroup(tabs[index]))
                workspaces.setGroupColor(color, for: group)
                workspaces.setGroupIcon(icons[index], for: group)
                if named { workspaces.renameGroup(group, to: color.name.capitalized) }
                if collapsed, index > 0 { workspaces.setCollapsed(true, group) }
            }
            workspaces.select(tabs[0])
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 2300, height: Int(StripLayout.compactHeight)))
            view.model = StripModel(items: workspaces.strips[0].tabs.map { .init(tab: $0, apps: ["Notes"], image: nil) },
                                    groups: workspaces.stripGroups(on: "A"), activeIndex: 0)
            _ = try render(view, dark: dark, to: "colors-\(named ? "named" : "unnamed")-\(collapsed ? "closed" : "open")-\(dark ? "dark" : "light")")
        } } }
    }

    func testAnUnnamedClosedGroupWithAnEmojiShowsItsColor() throws {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
        view.model = grouped(6, named: false, collapsed: true)
        let bitmap = try render(view, dark: true, to: "group-emoji-closed-dark")
        let chip = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true).chip(1)
        let found = try XCTUnwrap(RGB(try XCTUnwrap(bitmap.colorAt(x: Int(chip.midX - 8) * 2, y: Int(chip.midY * 2)))))
        XCTAssertEqual(found.hex, view.model.groups[1].group.color.rgb.hex)
    }

    func testCustomGroupColorsOutlineTheSelectedTab() throws {
        for dark in [false, true] {
            for hex in ["#FFFFFF", "#101010", "#FF7A00"] {
                let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                var model = grouped(6, named: true, collapsed: false)
                var workspaces = Workspaces(displays: ["A"])
                workspaces.addTab()
                workspaces.addTab()
                let group = try XCTUnwrap(workspaces.addToNewGroup(workspaces.strips[0].tabs[1].id))
                workspaces.add(workspaces.strips[0].tabs[2].id, to: group)
                workspaces.setGroupColor(TabColor(custom: try XCTUnwrap(RGB(hex: hex))), for: group)
                workspaces.setGroupIcon("star.fill", for: group)
                model.groups = workspaces.stripGroups(on: "A")
                view.model = model
                let bitmap = try render(view, dark: dark, to: "group-custom-\(hex.dropFirst())-\(dark ? "dark" : "light")")
                let tab = StripLayout(width: 1512, count: 6, groups: model.groups, hasOther: true).tab(1)
                let line = try XCTUnwrap(RGB(try XCTUnwrap(bitmap.colorAt(x: Int(tab.midX * 2), y: Int(tab.minY + 1) * 2))))
                let bar = try XCTUnwrap(RGB(try XCTUnwrap(bitmap.colorAt(x: 72, y: 2))))
                XCTAssertGreaterThan(line.contrast(with: bar), 1.8, "\(hex), dark \(dark)")
            }
        }
    }

    func testGapsBetweenTabsRender() throws {
        for dark in [false, true] {
            for count in [6, 20] {
                let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
                view.model = grouped(count, named: true, collapsed: false)
                for (name, spot) in [("plain", TabSpot(index: 4)), ("before-group", TabSpot(index: 1)), ("inside", TabSpot(index: 2, group: view.model.groups[0].group.id))] {
                    view.model.dropTarget = .newTab("A", at: spot)
                    _ = try render(view, dark: dark, to: "gap-\(count)-\(name)-\(dark ? "dark" : "light")")
                }
            }
        }
    }

    func testClickingAChipOnceOrTwiceActsOnceAndDraggingMovesIt() throws {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: 26))
        view.model = grouped(6, named: true, collapsed: false)
        let layout = StripLayout(width: 1512, count: 6, groups: view.model.groups, hasOther: true)
        var actions: [String] = []
        view.onAction = { action in
            switch action {
            case .clickGroup(let id): actions.append("click \(id == view.model.groups[0].group.id)")
            case .moveGroup(_, let index): actions.append("move \(index)")
            case .place(_, let spot): actions.append("place \(spot.index) \(spot.group == nil)")
            case .groupMenu: actions.append("menu")
            case .select: break
            default: actions.append("other")
            }
        }
        view.mouseDown(with: try mouse(.leftMouseDown, layout.chip(0).midX))
        view.mouseUp(with: try mouse(.leftMouseUp, layout.chip(0).midX + 2))
        view.mouseDown(with: try mouse(.leftMouseDown, layout.chip(0).midX, clicks: 2))
        view.mouseUp(with: try mouse(.leftMouseUp, layout.chip(0).midX, clicks: 2))
        view.rightMouseDown(with: try mouse(.rightMouseDown, layout.chip(0).midX))
        view.mouseDown(with: try mouse(.leftMouseDown, layout.chip(0).midX))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 45))
        view.mouseUp(with: try mouse(.leftMouseUp, 45))
        view.mouseDown(with: try mouse(.leftMouseDown, layout.tab(1).midX))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 60))
        view.mouseUp(with: try mouse(.leftMouseUp, 60))
        XCTAssertEqual(actions, ["click true", "menu", "move 0", "place 0 true"])
    }

    func testOtherActiveRenders() throws {
        for dark in [false, true] {
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
            view.model = model(20)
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
                view.model.dropTarget = name == "plus" ? .newTab("A") : .tab(name == "other" ? view.model.other!.tab.id : view.model.items[3].tab.id)
                _ = try render(view, dark: dark, to: "drop-\(name)-\(count)-\(look)")
            }
            _ = try render(DockPreviewView(frame: CGRect(x: 0, y: 0, width: 400, height: 260)), dark: dark, to: "dock-\(look)")
        }
    }

    func testRightClickingOtherDoesNothing() throws {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: 26))
        view.model = model(5)
        var actions = 0
        view.onAction = { _ in actions += 1 }
        let layout = StripLayout(width: 1512, count: 5, hasOther: true)
        func click(_ x: CGFloat) throws {
            view.rightMouseDown(with: try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: x, y: 12), modifierFlags: [],
                                                                       timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try click(layout.other!.midX)
        XCTAssertEqual(actions, 0)
        try click(layout.tab(0).midX)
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
        view.model = grouped(20, named: true, collapsed: false)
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

    func testTheGroupMenuCollapsesAndExpandsWithoutSwitchingTabs() throws {
        var desk = desk()
        let grouped = desk.workspaces.strips[0].tabs[0].id
        let home = try XCTUnwrap(desk.perform(.newTab()).tab)
        let group = try XCTUnwrap(desk.perform(.newGroup(grouped)).group)
        for (title, isCollapsed) in [("Collapse Group", true), ("Expand Group", false)] {
            let menu = GroupMenuBuilder(workspaces: desk.workspaces, group: try XCTUnwrap(desk.workspaces.group(group)), displayNames: [],
                                        act: { _ = try? desk.perform($0) }, rename: {}, pickColor: {}, pickIcon: {}).build()
            press(menu.item(withTitle: title))
            XCTAssertEqual(desk.workspaces.group(group)?.isCollapsed, isCollapsed)
            XCTAssertEqual(desk.workspaces.strips[0].activeID, home)
        }
    }

    func testTheBarMenuHoldsNewTabNewTabGroupAndSettings() {
        var actions: [Action] = []
        var pressed: [String] = []
        let menu = BarMenuBuilder(display: "A", act: { actions.append($0) }, newGroup: { pressed.append("group") }, openSettings: { pressed.append("settings") }).build()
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
        let other = desk.workspaces.addTab()!
        try desk.perform(.newGroup(other))
        XCTAssertEqual(menu(desk).items.map(\.title), ["Edit Layout…", "Bring to Front", "", "Add Tab to New Group", "Add Tab to Group"])
        try desk.perform(.newGroup(desk.workspaces.strips[0].tabs[0].id))
        XCTAssertEqual(menu(desk).items.map(\.title), ["Edit Layout…", "Bring to Front", "", "Add Tab to New Group", "Add Tab to Group", "Remove from Group"])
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
