import AppKit
import TileCore
import XCTest
@testable import TabtopUI

final class StripRenderTests: XCTestCase {
    private let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../.build/strip-previews").standardizedFileURL

    private func model(_ count: Int) -> StripModel {
        let apps = ["Mail", "Safari", "Notes", "Preview", "Music"]
        let open = [["Mail"], ["Chrome", "iTerm2", "Obsidian", "Mattermost", "Claude"], [], ["Blender", "Bambu Studio"], ["Music", "Code"]]
        let items = (0..<count).map { index -> StripModel.Item in
            var tab = index % 5 == 0 ? Tab(name: "My mail") : Tab()
            if index % 5 == 1 { tab.color = .blue }
            if index % 5 == 3 { tab.color = .green; tab.icon = "cube.fill" }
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
                    let view = StripView(frame: CGRect(x: 0, y: 0, width: width, height: Int(StripLayout.height)))
                    view.model = model(count)
                    if count == 5 {
                        let layout = StripLayout(width: CGFloat(width), count: count, hasOther: true)
                        view.hoverPoint = CGPoint(x: layout.closeButton(3).midX, y: layout.closeButton(3).midY)
                    }
                    let bitmap = try render(view, dark: dark, to: "\(width)-\(count)-\(dark ? "dark" : "light")")
                    let layout = StripLayout(width: CGFloat(width), count: count, hasOther: count > 1)
                    let active = layout.tab(view.model.activeIndex!)
                    let inside = try XCTUnwrap(bitmap.colorAt(x: Int(active.minX + 6) * 2, y: Int(active.midY) * 2))
                    let outside = try XCTUnwrap(bitmap.colorAt(x: 4 * 2, y: Int(StripLayout.height)))
                    XCTAssertGreaterThan(abs(inside.brightnessComponent - outside.brightnessComponent), 0.05)
                }
            }
        }
    }

    func testOtherActiveRenders() throws {
        for dark in [false, true] {
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.height)))
            view.model = model(20)
            view.model.activeIndex = nil
            view.model.isOtherActive = true
            _ = try render(view, dark: dark, to: "other-active-\(dark ? "dark" : "light")")
        }
    }

    func testTipsListEveryApp() {
        XCTAssertEqual(model(2).items[1].tip, "Chrome / iTerm2 / Obsidian / Mattermost / Claude")
        XCTAssertEqual(model(2).items[0].tip, "My mail: Mail")
        XCTAssertEqual(model(2).other?.tip, "Other: Blender / Cursor")
    }

    func testRedrawIsFast() {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 2560, height: Int(StripLayout.height)))
        view.model = model(20)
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
    func testEveryShortcutIsUniqueAndRegisters() {
        let combinations = HotKey.all.map { "\($0.keyCode)-\($0.modifiers)" }
        XCTAssertEqual(Set(combinations).count, HotKey.all.count)
        XCTAssertEqual(HotKey.all.count, 37)
        XCTAssertEqual(HotKeys { _ in }.failed, [])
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
    private func menu(displays: Int, other: Bool = false, workspaces: Workspaces = Workspaces(displays: ["A"])) -> NSMenu {
        return TabMenuBuilder(workspaces: workspaces, tab: other ? workspaces.other(on: "A")! : workspaces.strips[0].tabs[0],
                              displayNames: (0..<displays).map { ("\($0)", "Display \($0)") },
                              currentApp: MenuApp(bundleID: "a", name: "Mail"), apps: [MenuApp(bundleID: "a", name: "Mail")],
                              tabNames: [(workspaces.strips[0].tabs[0].id, "One")], otherApps: [MenuApp(bundleID: "a", name: "Mail", window: 3)],
                              act: { _, _ in }, rename: {}, addTitleRule: {}).build()
    }

    func testOnlyTabCannotBeClosed() {
        for title in ["Close Tab", "Close Other Tabs", "Close Tabs to the Right"] {
            XCTAssertEqual(menu(displays: 1).item(withTitle: title)?.isEnabled, false, title)
        }
    }

    func testMoveToDisplayNeedsTwoDisplays() {
        XCTAssertNil(menu(displays: 1).item(withTitle: "Move to Display"))
        XCTAssertNotNil(menu(displays: 2).item(withTitle: "Move to Display"))
    }

    func testLayoutChoicesThatNeedTilesAreOffInAFreeTab() {
        for kind in [LayoutKind.even, .free] {
            var desk = Desk(displays: [DisplayArea(id: "A", bounds: .zero, usable: .zero)])
            desk.setLayout(kind, of: desk.workspaces.strips[0].activeID)
            let layout = menu(displays: 1, workspaces: desk.workspaces).item(withTitle: "Layout")?.submenu
            for title in ["Gaps", "Even Out Sizes", "Tile New Windows", "Float New Windows"] {
                XCTAssertEqual(layout?.item(withTitle: title)?.isEnabled, kind == .even, title)
            }
        }
    }

    func testOtherMenuOffersBothChoicesPerApp() {
        let menu = menu(displays: 1, other: true)
        XCTAssertNil(menu.item(withTitle: "Close Tab"))
        XCTAssertNil(menu.item(withTitle: "Duplicate"))
        XCTAssertNotNil(menu.item(withTitle: "Layout"))
        let app = menu.item(withTitle: "Mail")?.submenu
        XCTAssertEqual(app?.item(withTitle: "Always Open This Window In")?.submenu?.items.map(\.title), ["One"])
        XCTAssertEqual(app?.item(withTitle: "Always Open All Windows In")?.submenu?.items.map(\.title), ["One"])
    }

    func testEveryTabIconExists() {
        for icon in TabMenuBuilder.icons {
            XCTAssertNotNil(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil), icon.symbol)
        }
    }
}
