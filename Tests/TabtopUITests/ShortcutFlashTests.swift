// SPDX-License-Identifier: MIT

import AppKit
@testable import TileCore
import XCTest
@testable import TabtopUI

final class ShortcutFlashTests: XCTestCase {
    private let screen = CGRect(x: -30_000, y: -30_000, width: 1512, height: 982)

    private func shortcut(_ text: String) -> Shortcut { Shortcut(text: text)! }

    private func wait(_ time: Double) { RunLoop.main.run(until: Date().addingTimeInterval(time)) }

    func testItIsLargeAndInTheMiddleOfTheScreen() {
        let view = ShortcutKeysView()
        view.shortcut = shortcut("ctrl+opt+cmd+9")
        let frame = ShortcutFlash.frame(view.fittingSize, in: screen)
        XCTAssertEqual(frame.midX, screen.midX, accuracy: 1)
        XCTAssertEqual(frame.midY, screen.midY, accuracy: 1)
        XCTAssertEqual(frame.height, 256)
        XCTAssertTrue(screen.contains(frame))
    }

    func testALongShortcutShrinksToFitANarrowScreen() {
        let narrow = CGRect(x: -30_000, y: -30_000, width: 1080, height: 1920)
        let flash = ShortcutFlash()
        flash.flash(shortcut("ctrl+opt+shift+cmd+forwarddelete"), in: narrow)
        XCTAssertTrue(narrow.contains(flash.frame))
        XCTAssertLessThan(flash.frame.height, 256)
        flash.flash(shortcut("opt+1"), in: narrow)
        XCTAssertEqual(flash.frame.height, 256)
        flash.end()
    }

    func testItIsGoneInHalfASecond() {
        let flash = ShortcutFlash()
        flash.reducesMotion = { false }
        flash.flash(shortcut("opt+1"), in: screen)
        XCTAssertTrue(flash.isVisible)
        XCTAssertFalse(flash.isOpaque)
        wait(0.5)
        XCTAssertFalse(flash.isVisible)
    }

    func testItLeavesByItselfAndNeverTakesClicksOrKeys() {
        for reducesMotion in [false, true] {
            let flash = ShortcutFlash()
            flash.reducesMotion = { reducesMotion }
            flash.flash(shortcut("opt+1"), in: screen, for: 0.3)
            XCTAssertEqual(flash.alphaValue, reducesMotion ? 1 : 0, accuracy: 0.2)
            XCTAssertTrue(flash.isVisible)
            XCTAssertTrue(flash.ignoresMouseEvents)
            XCTAssertFalse(flash.isKeyWindow || flash.canBecomeKey || flash.canBecomeMain)
            wait(1)
            XCTAssertFalse(flash.isVisible)
        }
    }

    func testASecondFlashGetsItsFullTime() {
        let flash = ShortcutFlash()
        flash.flash(shortcut("opt+1"), in: screen, for: 0.2)
        flash.flash(shortcut("opt+2"), in: screen, for: 1)
        wait(0.7)
        XCTAssertTrue(flash.isVisible)
        flash.end()
        wait(0.8)
        XCTAssertFalse(flash.isVisible)
    }

    func testDrawsTheFlashOverTheMiddleOfTheScreen() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let area = CGRect(x: 0, y: 0, width: 900, height: 560)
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

        for (name, clicked) in [("group", tabs[0]), ("loose", tabs[4]), ("other", other.tab.id)] {
            var before = desk
            try before.perform(.selectTab(tabs[3]))
            let shown = name == "other" ? shortcut("ctrl+cmd+9") : try XCTUnwrap(before.shortcut(for: .selectTab(clicked)))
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
                    stripView.model.shown = nil
                }
                let keys = ShortcutKeysView()
                keys.shortcut = shown
                keys.frame = ShortcutFlash.frame(keys.fittingSize, in: area)
                scene.addSubview(stripView)
                scene.addSubview(keys)
                let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(area.width * 2), pixelsHigh: Int(area.height * 2), bitsPerSample: 8,
                                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                bitmap.size = area.size
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                NSColor(white: dark ? 0.22 : 0.82, alpha: 1).setFill()
                area.fill()
                for column in 0..<2 {
                    NSColor(white: dark ? 0.12 : 0.98, alpha: 1).setFill()
                    let window = CGRect(x: 12 + CGFloat(column) * 442, y: 12, width: 434, height: 490)
                    NSBezierPath(roundedRect: window, xRadius: 10, yRadius: 10).fill()
                    NSColor(white: dark ? 0.6 : 0.35, alpha: 1).setFill()
                    for line in 0..<22 { CGRect(x: window.minX + 20, y: window.minY + 20 + CGFloat(line) * 20, width: 300 + CGFloat(line * 37 % 90), height: 7).fill() }
                }
                NSGraphicsContext.restoreGraphicsState()
                scene.cacheDisplay(in: area, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("flash-\(name)-\(dark ? "dark" : "light").png"))
            }
        }
    }
}
