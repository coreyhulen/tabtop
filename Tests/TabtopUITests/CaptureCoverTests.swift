// SPDX-License-Identifier: MIT

import AppKit
@testable import TileCore
import XCTest
@testable import TabtopUI

final class CaptureCoverTests: XCTestCase {
    private typealias CaptureWindow = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    private let offScreen = CGPoint(x: -30_000, y: -30_000)

    private func strip(tabNames: [String], groupName: String, width: CGFloat = 1512, appearance: NSAppearance.Name = .aqua) -> StripPanel {
        let panel = StripPanel(frame: CGRect(origin: offScreen, size: CGSize(width: width, height: StripLayout.compactHeight)))
        panel.appearance = NSAppearance(named: appearance)
        var workspaces = Workspaces(displays: ["A"])
        while workspaces.strips[0].tabs.count < tabNames.count { workspaces.addTab() }
        let ids = workspaces.strips[0].tabs.map(\.id)
        for (id, name) in zip(ids, tabNames) { workspaces.rename(id, to: name) }
        let group = workspaces.addToNewGroup(ids[1])!
        for id in ids.dropFirst(2) { workspaces.add(id, to: group) }
        workspaces.setGroupIcon("star.fill", for: group)
        workspaces.renameGroup(group, to: groupName)
        workspaces.select(ids[1])
        let other = StripModel.Item(tab: Tab(name: "Other", icon: "tray.full.fill"), apps: [], image: nil)
        panel.strip.model = StripModel(workspaces.strips[0], in: workspaces) { .init(tab: $0, apps: [], image: nil) }
        panel.strip.model.other = other
        return panel
    }

    private func drawing(of view: NSView) -> NSBitmapImageRep {
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func capture(_ window: NSWindow) throws -> NSBitmapImageRep {
        let call = try XCTUnwrap(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let image = unsafeBitCast(call, to: CaptureWindow.self)(.null, 8, UInt32(window.windowNumber), 1 | 16)
        guard let image = image?.takeRetainedValue() else { throw XCTSkip("This Mac does not let the test capture its own window.") }
        return NSBitmapImageRep(cgImage: image)
    }

    private func isGray(_ bitmap: NSBitmapImageRep, at point: CGPoint, in window: NSWindow) -> Bool {
        let scale = CGFloat(bitmap.pixelsWide) / window.frame.width
        guard let color = bitmap.colorAt(x: Int(point.x * scale), y: Int(point.y * scale)) else { return false }
        return [color.redComponent, color.greenComponent, color.blueComponent].allSatisfy { abs($0 - 0.5) < 0.03 }
    }

    private func namesDrawn(by view: StripView) -> [CGRect] {
        var drawn: [CGRect] = []
        let previous = view.onNamesDrawn
        view.onNamesDrawn = { drawn = $0 }
        _ = drawing(of: view)
        view.onNamesDrawn = previous
        return drawn
    }

    func testEveryPixelThatDependsOnANameIsCovered() {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for width in [700, 1512] as [CGFloat] {
                let first = strip(tabNames: ["Lawsuit", "Payroll gjpq", "A very long name that is cut off somewhere near its end", "Bank"], groupName: "Work", width: width, appearance: appearance).strip
                let second = strip(tabNames: ["tiuswaL", "qpjg lloryaP", "dne sti raen erehwemos ffo tuc si taht eman gnol yrev A", "knaB"], groupName: "kroW", width: width, appearance: appearance).strip
                let areas = namesDrawn(by: first)
                XCTAssertEqual(areas, namesDrawn(by: second))
                XCTAssertEqual(areas.count, 6)
                let (one, two) = (drawing(of: first), drawing(of: second))
                let scale = CGFloat(one.pixelsWide) / width
                var different = 0
                var uncovered: [CGPoint] = []
                for y in 0..<one.pixelsHigh {
                    for x in 0..<one.pixelsWide where one.colorAt(x: x, y: y) != two.colorAt(x: x, y: y) {
                        different += 1
                        let point = CGPoint(x: (CGFloat(x) + 0.5) / scale, y: (CGFloat(y) + 0.5) / scale)
                        if !areas.contains(where: { $0.contains(point) }) { uncovered.append(point) }
                    }
                }
                XCTAssertGreaterThan(different, 100)
                XCTAssertEqual(uncovered, [])
            }
        }
    }

    func testANameBeingTypedIsCovered() {
        let panel = strip(tabNames: ["One", "Two", "Three"], groupName: "Work")
        panel.strip.beginRenaming(panel.strip.model.items[1].tab.id)
        let field = panel.strip.subviews.compactMap { $0 as? NSTextField }.first
        XCTAssertNotNil(field)
        XCTAssertTrue(namesDrawn(by: panel.strip).contains { $0.contains(field!.frame) })
        panel.strip.endRenaming(saving: false)
        panel.orderOut(nil)
    }

    func testANameThatMovesIsCoveredInBothPlacesUntilTheOldPictureIsGone() {
        let (old, new) = (CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 50, y: 0, width: 10, height: 10))
        var cover = NameCover()
        XCTAssertTrue(cover.drew([old]))
        XCTAssertFalse(cover.drew([old]))
        _ = cover.settle()
        XCTAssertTrue(cover.drew([new]))
        XCTAssertEqual(cover.covered, [old, new])
        XCTAssertTrue(cover.settle())
        XCTAssertEqual(cover.covered, [old, new])
        XCTAssertFalse(cover.settle())
        XCTAssertEqual(cover.covered, [new])
    }

    func testMacOSCoversOnlyTheNamesAndOnlyWhileTheSettingIsOn() throws {
        let panel = strip(tabNames: ["One", "Two", "Three"], groupName: "Work")
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        panel.strip.displayIfNeeded()
        let names = namesDrawn(by: panel.strip)
        XCTAssertEqual(names.count, 5)
        let corners = names.map { CGPoint(x: $0.minX + 1, y: $0.minY + 1) }
        let settings = CGPoint(x: panel.frame.width - 3, y: 3)
        XCTAssertFalse(corners.contains { isGray(try! capture(panel), at: $0, in: panel) })
        panel.hidesNames = true
        try XCTSkipUnless(CaptureCover.isAvailable, "This macOS has no call to cover part of a window.")
        let covered = try capture(panel)
        XCTAssertTrue(corners.allSatisfy { isGray(covered, at: $0, in: panel) })
        XCTAssertFalse(isGray(covered, at: settings, in: panel))
        let previews = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
        try covered.representation(using: .png, properties: [:])?.write(to: previews.appendingPathComponent("captured-strip.png"))
        panel.hidesNames = false
        XCTAssertFalse(corners.contains { isGray(try! capture(panel), at: $0, in: panel) })
    }

    func testOtherWindowsAreLeftOutOfCapturesOnlyWhileTheSettingIsOn() throws {
        let hoverText = try XCTUnwrap(NSClassFromString("NSToolTipPanel") as? NSPanel.Type)
        let windows = [NSPanel.self, hoverText].map { type in
            let window = type.init(contentRect: CGRect(origin: offScreen, size: CGSize(width: 80, height: 40)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.backgroundColor = .red
            window.orderFrontRegardless()
            return window
        }
        defer { windows.forEach { $0.orderOut(nil) } }
        let hider = WindowHider()
        for hides in [false, true, false, true, false] {
            hider.isOn = hides
            for window in windows {
                window.orderOut(nil)
                window.orderFrontRegardless()
                XCTAssertTrue(NSApp.windows.contains(window))
                let captured = try capture(window)
                let middle = try XCTUnwrap(captured.colorAt(x: captured.pixelsWide / 2, y: captured.pixelsHigh / 2))
                XCTAssertEqual(middle.alphaComponent, hides ? 0 : 1, accuracy: 0.01)
                if !hides { XCTAssertGreaterThan(middle.redComponent, 0.8) }
            }
        }
    }

    func testWindowsWithoutNamesOfTheirOwnAreNotLeftOutAsAWhole() {
        XCTAssertFalse(WindowHider.showsNames(StripPanel(frame: CGRect(x: 0, y: 0, width: 100, height: StripLayout.compactHeight))))
        XCTAssertFalse(WindowHider.showsNames(DockPreview()))
        XCTAssertFalse(WindowHider.showsNames(ShortcutFlash()))
        XCTAssertTrue(WindowHider.showsNames(NSPanel()))
    }
}
