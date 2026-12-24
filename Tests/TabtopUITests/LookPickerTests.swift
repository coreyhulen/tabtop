// SPDX-License-Identifier: MIT

import AppKit
@testable import TileCore
import XCTest
@testable import TabtopUI

final class LookPickerTests: XCTestCase {
    private static let catalog = IconCatalog.load()
    private let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../.build/strip-previews").standardizedFileURL

    private func save(_ view: NSView, _ name: String) throws {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    func testEveryOfferedIconCanBeDrawn() {
        let catalog = Self.catalog
        print("Icons: \(catalog.symbols.count) symbols, \(catalog.emoji.count) emoji")
        XCTAssertGreaterThan(catalog.symbols.count, 3000)
        XCTAssertGreaterThan(catalog.emoji.count, 900)
        XCTAssertEqual(catalog.symbols.filter { !IconCatalog.exists($0.icon) }.map(\.icon), [])
        XCTAssertEqual(Set((catalog.symbols + catalog.emoji).map(\.icon)).count, catalog.symbols.count + catalog.emoji.count)
        XCTAssertFalse(catalog.symbols.contains { $0.icon == "accessibility" || $0.icon == "1.lane.ar" })
        XCTAssertTrue(catalog.emoji.allSatisfy { IconCatalog.isEmoji($0.icon) })
        for icon in IconCatalog.common { XCTAssertTrue(catalog.symbols.contains { $0.icon == icon.symbol }, icon.symbol) }
    }

    func testEveryEmojiForNewGroupsIsAnIcon() {
        XCTAssertEqual(GroupEmoji.all.filter { !IconCatalog.isUsable($0) || !IconCatalog.isEmoji($0) }, [])
        XCTAssertEqual(Set(GroupEmoji.all).count, GroupEmoji.all.count)
    }

    func testAMissingListFallsBackToTheCommonIcons() {
        XCTAssertEqual(IconCatalog.load(from: URL(fileURLWithPath: "/nowhere")).symbols.map(\.icon), IconCatalog.common.map(\.symbol))
    }

    func testSearching() {
        let model = IconPickerModel()
        model.catalog = Self.catalog
        XCTAssertEqual(model.sections.map(\.id), ["Symbols"])
        model.text = "Rocket"
        XCTAssertTrue(model.sections.last!.choices.contains { $0.icon == "🚀" })
        model.text = "house fill"
        XCTAssertEqual(model.sections.first?.choices.first?.icon, "house.fill")
        model.text = "zzzzz"
        XCTAssertEqual(model.sections, [])
        model.text = " 👩🏽‍🚀 "
        XCTAssertEqual(model.sections.first?.choices.map(\.icon), ["👩🏽‍🚀"])
        for plain in ["1", "a", "#"] { XCTAssertNil(IconCatalog.typedEmoji(plain), plain) }
    }

    func testPickingClosesOnceAndSetsTheIcon() {
        let picker = IconPicker()
        var events: [String] = []
        picker.prepare(current: nil, onClose: { events.append("closed") }) { events.append($0) }
        picker.model.catalog = Self.catalog
        picker.model.pickFirst()
        XCTAssertEqual(events, [])
        picker.model.text = "star.fill"
        picker.model.pickFirst()
        picker.close()
        XCTAssertEqual(events, ["star.fill", "closed"])
    }

    func testThePickerRenders() throws {
        for (name, dark, text) in [("symbols", true, ""), ("search", false, "star")] {
            let picker = IconPicker()
            picker.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            picker.prepare(current: "star.fill", onClose: {}) { _ in }
            picker.model.catalog = Self.catalog
            picker.model.text = text
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            try save(picker.contentView!.superview!, "picker-\(name)")
            XCTAssertFalse(picker.isVisible)
        }
    }

    func testTheColorPickerReportsChangesToTheItemItBeganWith() {
        let picker = ColorPicker()
        var events: [String] = []
        picker.begin(from: .rust, change: { events.append("a \($0.name)") }) { events.append("a done \($0?.name ?? "none")") }
        picker.update(to: TabColor.rust.nsColor)
        picker.update(to: NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 0.2))
        picker.update(to: NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1))
        picker.begin(from: nil, change: { events.append("b \($0.name)") }) { events.append("b done \($0?.name ?? "none")") }
        picker.finish()
        picker.finish()
        picker.update(to: .black)
        XCTAssertEqual(events, ["a #FF8000", "a done #FF8000", "b done none"])
    }

    func testTheColorPanelOpensInsideTheScreen() {
        let area = CGRect(x: -100, y: 50, width: 1000, height: 800)
        let size = CGSize(width: 250, height: 400)
        for point in [CGPoint(x: -100, y: 850), CGPoint(x: 900, y: 50), CGPoint(x: 300, y: 2000)] {
            XCTAssertTrue(area.contains(CGRect(origin: ColorPicker.origin(near: point, size: size, in: area), size: size)))
        }
    }

    func testMenusOfferRecentColorsAndTheCurrentIcon() {
        let orange = TabColor(custom: RGB(red: 1, green: 0.5, blue: 0))
        let other = TabColor(custom: RGB(red: 0, green: 0.5, blue: 0))
        var picked: [TabColor?] = []
        let colors = ItemLook.colorItems(current: orange, recent: [other], allowsNone: true, pick: {}) { picked.append($0) }
        XCTAssertEqual(colors.suffix(3).map(\.title), ["#FF8000", "#008000", "Custom Color…"])
        XCTAssertEqual(colors.filter { $0.state == .on }.map(\.title), ["#FF8000"])
        _ = colors[colors.count - 2].target?.perform(colors[colors.count - 2].action)
        XCTAssertEqual(picked, [other])
        let icons = ItemLook.iconItems(none: "No Icon", current: "🚀", more: {}) { _ in }
        XCTAssertEqual(icons.prefix(2).map(\.title), ["No Icon", "Emoji"])
        XCTAssertEqual(icons.filter { $0.state == .on }.count, 1)
        XCTAssertEqual(icons.last?.title, "More Icons…")
    }

    func testIconsAndCustomColorsRender() throws {
        let looks: [(icon: String?, hex: String, name: String)] = [
            ("briefcase.fill", "#FFFFFF", "White"), ("🚀", "#000000", "Black"), ("star.fill", "#1F1F1F", ""), ("🎨", "#DEE0E6", ""),
            ("no.such.symbol", "#FF8000", "Missing"), ("no.such.symbol", "#7A3CFF", ""), (nil, "#FFF36B", "Plain"),
        ]
        for height in [StripLayout.compactHeight, StripLayout.tallHeight] { for dark in [false, true] { for collapsed in [false, true] {
            var w = Workspaces(displays: ["A"])
            while w.strips[0].tabs.count < looks.count * 2 { w.addTab() }
            let tabs = w.strips[0].tabs.map(\.id)
            for (index, look) in looks.enumerated() {
                let color = TabColor(custom: RGB(hex: look.hex)!)
                let group = w.addToNewGroup(tabs[index * 2])!
                w.add(tabs[index * 2 + 1], to: group)
                w.renameGroup(group, to: look.name)
                w.setGroupIcon(look.icon, for: group)
                w.setGroupColor(color, for: group)
                w.setColor(color, for: tabs[index * 2])
                w.setIcon(look.icon ?? "bolt.fill", for: tabs[index * 2])
                w.select(tabs[2])
                if collapsed, index != 1 { w.setCollapsed(true, group) }
            }
            let view = StripView(frame: CGRect(x: 0, y: 0, width: 1728, height: height))
            view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            view.model = StripModel(items: w.strips[0].tabs.map { .init(tab: $0, apps: ["Notes"], image: nil) },
                                    groups: w.stripGroups(on: "A"), activeIndex: w.strips[0].activeIndex)
            try save(view, "look-\(Int(height))-\(collapsed ? "closed" : "open")-\(dark ? "dark" : "light")")
        } } }
    }
}
