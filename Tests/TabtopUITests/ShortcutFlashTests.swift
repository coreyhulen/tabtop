// SPDX-License-Identifier: MIT

import AppKit
@testable import TileCore
import XCTest
@testable import TabtopUI

final class ShortcutFlashTests: XCTestCase {
    private let strip = CGRect(x: -30_000, y: -30_000, width: 1000, height: StripLayout.compactHeight)

    private func shortcuts(_ texts: String...) -> [Shortcut] { texts.map { Shortcut(text: $0)! } }

    private func wait(_ time: Double) { RunLoop.main.run(until: Date().addingTimeInterval(time)) }

    func testAModifierHeldForBothNumbersIsShownOnce() {
        let view = ShortcutKeysView()
        view.shortcuts = shortcuts("opt+1", "opt+2")
        XCTAssertEqual(view.steps, [["⌥", "1"], ["2"]])
        view.shortcuts = shortcuts("ctrl+cmd+9")
        XCTAssertEqual(view.steps, [["⌃", "⌘", "9"]])
    }

    func testItStaysUnderTheTabAndInsideTheScreen() {
        let size = CGSize(width: 100, height: 38)
        XCTAssertEqual(ShortcutFlash.frame(size, under: 500, of: strip).midX, strip.minX + 500)
        XCTAssertGreaterThan(ShortcutFlash.frame(size, under: 5, of: strip).minX, strip.minX)
        XCTAssertLessThan(ShortcutFlash.frame(size, under: 995, of: strip).maxX, strip.maxX)
        XCTAssertLessThan(ShortcutFlash.frame(size, under: 500, of: strip).maxY, strip.minY)
    }

    func testItLeavesByItselfAndNeverTakesClicksOrKeys() {
        for reducesMotion in [false, true] {
            let flash = ShortcutFlash()
            flash.reducesMotion = { reducesMotion }
            flash.prepare(shortcuts("opt+1"))
            flash.place(under: 500, of: strip)
            var ended = 0
            flash.flash(for: 0.3) { ended += 1 }
            XCTAssertEqual(flash.alphaValue, reducesMotion ? 1 : 0, accuracy: 0.2)
            XCTAssertTrue(flash.isVisible)
            XCTAssertTrue(flash.ignoresMouseEvents)
            XCTAssertFalse(flash.isKeyWindow || flash.canBecomeKey || flash.canBecomeMain)
            wait(1)
            XCTAssertFalse(flash.isVisible)
            XCTAssertEqual(ended, 1)
        }
    }

    func testASecondFlashGetsItsFullTime() {
        let flash = ShortcutFlash()
        flash.prepare(shortcuts("opt+1"))
        flash.place(under: 500, of: strip)
        var ended: [String] = []
        flash.flash(for: 0.2) { ended.append("first") }
        flash.flash(for: 1) { ended.append("second") }
        wait(0.7)
        XCTAssertTrue(flash.isVisible)
        flash.end()
        wait(0.8)
        XCTAssertFalse(flash.isVisible)
        XCTAssertEqual(ended, [])
    }

    func testDrawsTheFlashUnderTheClickedTab() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let area = CGRect(x: 0, y: 0, width: 900, height: 90)
        var desk = Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()])
        let looks = [("Budget", "chart.pie.fill"), ("Garden plan", "leaf.fill"), ("Travel", "airplane"), ("Email", "envelope.fill"), ("Music", "music.note")]
        while desk.workspaces.strips[0].tabs.count < looks.count { desk.workspaces.addTab() }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        for (tab, look) in zip(tabs, looks) {
            desk.workspaces.rename(tab, to: look.0)
            desk.workspaces.setIcon(look.1, for: tab)
        }
        let group = try XCTUnwrap(desk.workspaces.addToNewGroup(tabs[0]))
        for tab in tabs[1...2] { desk.workspaces.add(tab, to: group) }
        desk.workspaces.renameGroup(group, to: "Home")
        desk.workspaces.setGroupIcon("🌻", for: group)
        let other = StripModel.Item(tab: Tab(name: "Other", icon: "tray.full.fill"), apps: [], image: nil)

        for (name, clicked) in [("group", tabs[1]), ("loose", tabs[4]), ("other", other.tab.id)] {
            var before = desk
            try before.perform(.selectTab(tabs[3]))
            let shown = name == "other" ? shortcuts("ctrl+cmd+9") : before.shortcuts(for: .selectTab(clicked))
            XCTAssertFalse(shown.isEmpty)
            if name != "other" { try before.perform(.selectTab(clicked)) }
            for dark in [false, true] {
                let scene = NSView(frame: area)
                scene.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                scene.wantsLayer = true
                let stripView = StripView(frame: CGRect(x: 0, y: area.height - StripLayout.compactHeight, width: area.width, height: StripLayout.compactHeight))
                stripView.model = StripModel(before.workspaces.strips[0], in: before.workspaces) { .init(tab: $0, apps: [], image: nil) }
                stripView.model.other = other
                if name == "other" {
                    stripView.model.activeIndex = nil
                    stripView.model.isOtherActive = true
                }
                let keys = ShortcutKeysView()
                keys.shortcuts = shown
                keys.frame = ShortcutFlash.frame(keys.fittingSize, under: stripView.middle(of: clicked), of: stripView.frame)
                scene.addSubview(stripView)
                scene.addSubview(keys)
                let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(area.width * 2), pixelsHigh: Int(area.height * 2), bitsPerSample: 8,
                                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                bitmap.size = area.size
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                NSColor(white: dark ? 0.22 : 0.82, alpha: 1).setFill()
                area.fill()
                NSGraphicsContext.restoreGraphicsState()
                scene.cacheDisplay(in: area, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("flash-\(name)-\(dark ? "dark" : "light").png"))
            }
        }
    }

    func testTheStripTellsWhenADragStarts() throws {
        var workspaces = Workspaces(displays: ["A"])
        while workspaces.strips[0].tabs.count < 3 { workspaces.addTab() }
        let tabs = workspaces.strips[0].tabs.map(\.id)
        let group = workspaces.addToNewGroup(tabs[0])!
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 1000, height: StripLayout.compactHeight))
        view.model = StripModel(workspaces.strips[0], in: workspaces) { .init(tab: $0, apps: [], image: nil) }
        XCTAssertNotNil(view.middle(of: .group(group)))
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            let point = view.convert(CGPoint(x: x, y: StripLayout.compactHeight - 13), to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                    eventNumber: 0, clickCount: 1, pressure: 1))
        }
        var moves = 0
        view.onTabsMoved = { moves += 1 }
        let x = view.middle(of: tabs[1])
        view.mouseDown(with: try mouse(.leftMouseDown, x))
        view.mouseUp(with: try mouse(.leftMouseUp, x))
        XCTAssertEqual(moves, 0)
        view.mouseDown(with: try mouse(.leftMouseDown, x))
        view.mouseDragged(with: try mouse(.leftMouseDragged, x + 40))
        XCTAssertTrue(view.isDragging)
        XCTAssertEqual(moves, 1)
    }
}
