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

    func testOtherActiveRenders() throws {
        for dark in [false, true] {
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.compactHeight)))
            view.model = model(20)
            view.model.activeIndex = nil
            view.model.isOtherActive = true
            _ = try render(view, dark: dark, to: "other-active-\(dark ? "dark" : "light")")
        }
    }

    func testDropTargetsTallStripAndPreviewRender() throws {
        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for (name, count) in [("tab", 5), ("tab", 20), ("plus", 5), ("other", 5)] {
                let view = StripView(frame: CGRect(x: 0, y: 0, width: 1512, height: Int(StripLayout.tallHeight)))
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
        XCTAssertEqual(model(2).items[1].tip, "Chrome / iTerm2 / Obsidian / Mattermost / Claude")
        XCTAssertEqual(model(2).items[0].tip, "My mail: Mail")
        XCTAssertEqual(model(2).other?.tip, "Other: Blender / Cursor")
    }

    func testRedrawIsFast() {
        let view = StripView(frame: CGRect(x: 0, y: 0, width: 2560, height: Int(StripLayout.compactHeight)))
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
    func testEveryStandardShortcutIsUniqueAndRegisters() {
        let keys = HotKeys { _ in }
        keys.register(Shortcuts())
        XCTAssertEqual(Set(Shortcuts().all.map(\.shortcut)).count, 37)
        XCTAssertEqual(keys.failed, [])
        let shared = Set(Shortcuts().all.map(\.shortcut)).intersection(HotKeys.usedByMacOS())
        print("Shortcuts macOS also uses: \(shared.map(\.label)) of \(HotKeys.usedByMacOS().count) known")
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

    private func menu(displays: Int = 1, _ desk: Desk? = nil, change: @escaping (@escaping (inout Desk) -> Void) -> Void = { _ in }) -> NSMenu {
        let desk = desk ?? self.desk()
        let tab = desk.workspaces.strips[0].tabs[0]
        let windows = MenuWindow.labels(desk.workspaces.windows(in: tab.id).map { ($0, "Parallels", $0 == 1 ? "macOS VM" : nil) })
        return TabMenuBuilder(desk: desk, tab: tab, displayNames: (0..<displays).map { ("\($0)", "Display \($0)") },
                              currentApp: MenuApp(bundleID: "a", name: "Mail"), apps: [MenuApp(bundleID: "a", name: "Mail")],
                              windows: windows, act: { change($1) }, bringToFront: { id in change { $0.bringToFront(id) } }, rename: {}, addTitleRule: {}).build()
    }

    private func press(_ item: NSMenuItem?) { _ = item?.target?.perform(item!.action) }

    func testOnlyTabCannotBeClosed() {
        for title in ["Close Tab", "Close Other Tabs", "Close Tabs to the Right"] {
            XCTAssertEqual(menu().item(withTitle: title)?.isEnabled, false, title)
        }
    }

    func testMoveToDisplayNeedsTwoDisplays() {
        XCTAssertNil(menu().item(withTitle: "Move to Display"))
        XCTAssertNotNil(menu(displays: 2).item(withTitle: "Move to Display"))
    }

    func testLayoutChoicesThatNeedTilesAreOffInAFreeTab() {
        for kind in [LayoutKind.even, .free] {
            let layout = menu(desk(kind)).item(withTitle: "Layout")?.submenu
            for title in ["Gaps", "Even Out Sizes", "Tile New Windows", "Float New Windows"] {
                XCTAssertEqual(layout?.item(withTitle: title)?.isEnabled, kind == .even, title)
            }
        }
    }

    func testFloatItemsListEveryWindowAndChangeOnlyThatWindow() {
        var desk = desk(windows: 2)
        let menu = menu(desk) { $0(&desk) }
        let windows = menu.item(withTitle: "Windows")!.submenu!
        let names = ["Parallels 1: macOS VM", "Parallels 2"]
        XCTAssertEqual(windows.items.map(\.title), ["Bring to Front"] + names + ["", "Float"] + names)
        press(windows.items[1])
        XCTAssertEqual(desk.workspaces.recent.first, 1)
        XCTAssertFalse(desk.isFloating(1))
        press(windows.items[5])
        XCTAssertTrue(desk.isFloating(1))
        XCTAssertFalse(desk.isFloating(2))
        press(menu.item(withTitle: "Always Float All Parallels Windows"))
        XCTAssertTrue(desk.workspaces.floats(.all("vm")))
        XCTAssertTrue(desk.isFloating(2))
        XCTAssertEqual(self.menu(desk).item(withTitle: "Always Float All Parallels Windows")?.state, .on)
    }

    func testFloatItemsAreOffInAFreeTabAndAnEmptyTab() {
        XCTAssertEqual(menu(desk(.free, windows: 1)).item(withTitle: "Float This Parallels Window")?.isEnabled, false)
        XCTAssertEqual(menu().item(withTitle: "Windows")?.isEnabled, false)
    }

    func testEveryTabIconExists() {
        for icon in TabMenuBuilder.icons {
            XCTAssertNotNil(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil), icon.symbol)
        }
    }
}
