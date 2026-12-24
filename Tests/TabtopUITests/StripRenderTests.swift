import AppKit
import TileCore
import XCTest
@testable import TabtopUI

final class StripRenderTests: XCTestCase {
    private let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../.build/strip-previews").standardizedFileURL

    private func model(_ count: Int) -> StripModel {
        let names = ["Mail", "Tab manager project", "Research", "3D printing", "Music"]
        let apps = ["Mail", "Safari", "Notes", "Preview", "Music"]
        let items = (0..<count).map { index -> StripModel.Item in
            var tab = Tab(name: names[index % 5])
            if index % 5 == 1 { tab.color = .blue }
            if index % 5 == 3 { tab.color = .green; tab.icon = "cube.fill" }
            let image = NSWorkspace.shared.icon(forFile: "/System/Applications/\(apps[index % 5]).app")
            return StripModel.Item(tab: tab, image: index % 5 == 2 ? nil : image)
        }
        return StripModel(items: items, activeIndex: min(1, count - 1))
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
                        let layout = StripLayout(width: CGFloat(width), count: count)
                        view.hoverPoint = CGPoint(x: layout.closeButton(3).midX, y: layout.closeButton(3).midY)
                    }
                    let bitmap = try render(view, dark: dark, to: "\(width)-\(count)-\(dark ? "dark" : "light")")
                    let layout = StripLayout(width: CGFloat(width), count: count)
                    let active = layout.tab(view.model.activeIndex)
                    let inside = try XCTUnwrap(bitmap.colorAt(x: Int(active.minX + 6) * 2, y: Int(active.midY) * 2))
                    let outside = try XCTUnwrap(bitmap.colorAt(x: (width - 5) * 2, y: Int(StripLayout.height)))
                    XCTAssertGreaterThan(abs(inside.brightnessComponent - outside.brightnessComponent), 0.05)
                }
            }
        }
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
        XCTAssertEqual(HotKey.all.count, 36)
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
    private func menu(displays: Int) -> NSMenu {
        let workspaces = Workspaces(displays: ["A"])
        return TabMenuBuilder(workspaces: workspaces, tab: workspaces.strips[0].tabs[0],
                              displayNames: (0..<displays).map { ("\($0)", "Display \($0)") },
                              currentApp: MenuApp(bundleID: "a", name: "Mail"), apps: [MenuApp(bundleID: "a", name: "Mail")],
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

    func testEveryTabIconExists() {
        for icon in TabMenuBuilder.icons {
            XCTAssertNotNil(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil), icon.symbol)
        }
    }
}
