// SPDX-License-Identifier: MIT

import AppKit
import XCTest
@testable import TabtopUI

final class TabtopIconTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../..").standardizedFileURL

    private func isDark(_ picture: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool { picture.colorAt(x: x, y: y)!.redComponent < 0.3 }

    private func write(_ picture: NSBitmapImageRep, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try XCTUnwrap(picture.representation(using: .png, properties: [:])).write(to: file)
    }

    func testWritesEveryPictureTheIconFileNeeds() throws {
        let previews = root.appendingPathComponent(".build/strip-previews")
        for file in TabtopIcon.iconSetFiles {
            let picture = TabtopIcon.bitmap(pixels: file.pixels)
            XCTAssertEqual(picture.pixelsWide, file.pixels)
            try write(picture, to: previews.appendingPathComponent("Tabtop.iconset/\(file.name)"))
        }
        try write(TabtopIcon.bitmap(pixels: 256), to: previews.appendingPathComponent("icon.png"))
    }

    func testCornersAreClearAtEverySize() {
        for file in TabtopIcon.iconSetFiles {
            XCTAssertEqual(TabtopIcon.bitmap(pixels: file.pixels).colorAt(x: 0, y: 0)!.alphaComponent, 0, file.name)
        }
    }

    func testGapsBetweenWindowsAreOneWholePixelAtTheSmallestSize() {
        let picture = TabtopIcon.bitmap(pixels: 16)
        XCTAssertEqual((3...12).map { isDark(picture, $0, 7) }, [true, true, true, true, true, false, true, true, true, true])
        XCTAssertEqual((7...12).map { isDark(picture, 10, $0) }, [true, true, false, true, true, true])
    }

    func testMenuBarImageFollowsTheMenuBarColor() throws {
        let image = TabtopIcon.menuBarImage()
        XCTAssertTrue(image.isTemplate)
        XCTAssertEqual(image.accessibilityDescription, "Tabtop")
        let picture = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36, bitsPerSample: 8, samplesPerPixel: 4,
                                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        picture.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        image.draw(in: CGRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        XCTAssertEqual(picture.colorAt(x: 18, y: 8)!.alphaComponent, 1)
        XCTAssertEqual(picture.colorAt(x: 18, y: 16)!.alphaComponent, 0)
        XCTAssertEqual(picture.colorAt(x: 1, y: 1)!.alphaComponent, 0)
        try write(picture, to: root.appendingPathComponent(".build/strip-previews/menu-bar-icon.png"))
    }

    func testTheAppIsBuiltWithTheIconFileInEverySize() throws {
        let icon = try XCTUnwrap(NSImage(contentsOf: root.appendingPathComponent("assets/Tabtop.icns")))
        XCTAssertEqual(Set(icon.representations.map(\.pixelsWide)), Set(TabtopIcon.iconSetFiles.map(\.pixels)))
        let script = try String(contentsOf: root.appendingPathComponent("scripts/build-app.sh"), encoding: .utf8)
        XCTAssertTrue(script.contains("cp assets/Tabtop.icns \"$staging/Contents/Resources/Tabtop.icns\""))
        XCTAssertTrue(script.contains("<key>CFBundleIconFile</key><string>Tabtop</string>"))
    }
}
