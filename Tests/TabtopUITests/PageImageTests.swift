// SPDX-License-Identifier: MIT

import AppKit
@testable import TileCore
import XCTest
@testable import TabtopUI

final class PageImageTests: XCTestCase {
    private final class Desktop: NSView {
        var windows: [(frame: CGRect, title: String, isActive: Bool)] = []
        var isDark = false
        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            let colors: [NSColor] = isDark ? [NSColor(red: 0.13, green: 0.16, blue: 0.30, alpha: 1), NSColor(red: 0.30, green: 0.16, blue: 0.34, alpha: 1)]
                : [NSColor(red: 0.62, green: 0.77, blue: 0.95, alpha: 1), NSColor(red: 0.90, green: 0.80, blue: 0.93, alpha: 1)]
            NSGradient(colors: colors)!.draw(in: bounds, angle: 60)
            windows.forEach(drawWindow)
        }

        private func drawWindow(_ window: (frame: CGRect, title: String, isActive: Bool)) {
            let shape = NSBezierPath(roundedRect: window.frame, xRadius: 10, yRadius: 10)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = .black.withAlphaComponent(0.3)
            shadow.shadowBlurRadius = 10
            shadow.shadowOffset = NSSize(width: 0, height: -3)
            shadow.set()
            NSColor(white: isDark ? 0.13 : 1, alpha: 1).setFill()
            shape.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            NSColor(white: isDark ? 0.2 : 0.93, alpha: 1).setFill()
            CGRect(x: window.frame.minX, y: window.frame.minY, width: window.frame.width, height: 28).fill()
            for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                (window.isActive ? color : NSColor(white: isDark ? 0.35 : 0.8, alpha: 1)).setFill()
                NSBezierPath(ovalIn: CGRect(x: window.frame.minX + 10 + CGFloat(index) * 19, y: window.frame.minY + 8, width: 12, height: 12)).fill()
            }
            let title = NSAttributedString(string: window.title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor(white: isDark ? 0.85 : 0.25, alpha: 1)])
            title.draw(at: CGPoint(x: window.frame.midX - title.size().width / 2, y: window.frame.minY + 6))
            NSColor(white: isDark ? 0.25 : 0.89, alpha: 1).setFill()
            var y = window.frame.minY + 50
            for share in [0.55, 0.85, 0.75, 0.9, 0.4, 0, 0.8, 0.7, 0.88, 0.3] {
                NSBezierPath(roundedRect: CGRect(x: window.frame.minX + 22, y: y, width: (window.frame.width - 44) * share, height: 9), xRadius: 4, yRadius: 4).fill()
                y += 24
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func write(_ view: NSView, _ name: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        let size = view.bounds.size
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8,
                                                    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    func testDrawsTheDesktopForTheWebPage() throws {
        let screen = CGRect(x: 0, y: 0, width: 1180, height: 400)
        var desk = Desk(displays: [DisplayArea(id: "A", bounds: screen, usable: screen).reservingStrip()])
        let looks = [("Email", "envelope.fill"), ("Garden plan", "leaf.fill"), ("Budget", "chart.pie.fill"), ("Travel", "airplane"), ("Music", "music.note")]
        while desk.workspaces.strips[0].tabs.count < looks.count { _ = desk.workspaces.addTab() }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        for (tab, look) in zip(tabs, looks) {
            desk.workspaces.rename(tab, to: look.0)
            desk.workspaces.setIcon(look.1, for: tab)
        }
        let group = try XCTUnwrap(desk.workspaces.addToNewGroup(tabs[1]))
        desk.workspaces.add(tabs[2], to: group)
        desk.workspaces.renameGroup(group, to: "Home")
        desk.workspaces.setGroupIcon("🌻", for: group)
        desk.workspaces.select(tabs[1])
        let titles: [WindowID: String] = [1: "Planting calendar", 2: "Seed list", 3: "Notes"]
        for id in titles.keys.sorted() {
            _ = desk.observe([WindowInfo(id: id, pid: 1, bundleID: "example.app", frame: CGRect(x: 100, y: 100, width: 400, height: 300))], arrival: .opened, versions: [:], now: 100)
            desk.moveByHand(id, to: tabs[1])
        }
        desk.setLayout(.widePlusTwo, of: tabs[1])
        desk.setGap(10, of: tabs[1])
        let places = desk.plan(focusing: false, now: 200).shows
        XCTAssertEqual(Set(places.map(\.window)), Set(titles.keys))
        for dark in [false, true] {
            let desktop = Desktop(frame: screen)
            desktop.isDark = dark
            desktop.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            desktop.windows = places.map { (CGRect(origin: $0.origin, size: $0.size ?? CGSize(width: 400, height: 300)), titles[$0.window]!, $0.window == 1) }
            let strip = StripView(frame: CGRect(x: 0, y: 0, width: screen.width, height: StripLayout.compactHeight))
            strip.model = StripModel(items: desk.workspaces.strips[0].tabs.map { .init(tab: $0, apps: [], image: nil) }, groups: desk.workspaces.stripGroups(on: "A"), activeIndex: 1,
                                     other: .init(tab: Tab(name: "Other", icon: "tray.full.fill"), apps: [], image: nil))
            desktop.addSubview(strip)
            try write(desktop, "page-desktop-\(dark ? "dark" : "light")")
        }
    }
}
