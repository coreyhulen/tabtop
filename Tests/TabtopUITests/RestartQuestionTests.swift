// SPDX-License-Identifier: MIT

import AppKit
import XCTest
@testable import TabtopUI

final class RestartQuestionTests: XCTestCase {
    private static let names = ["Mail", "Notes", "Calendar", "Maps", "Music", "Photos", "Reminders", "Contacts", "Messages", "Preview"]

    private func apps(_ count: Int) -> [RestartApp] {
        Self.names.prefix(count).enumerated().map { index, name in
            RestartApp(id: name, name: name, icon: NSWorkspace.shared.icon(forFile: "/System/Applications/\(name).app"), tabs: ["Email", "Garden plan", "", "Weekend, A tab with quite a long name"][index % 4])
        }
    }

    func testItAsksOnceAfterEachRestartAndNotOnTheFirstRun() {
        var (now, saved): (String?, String?) = ("one", nil)
        let check = RestartCheck(start: { now }, load: { saved }, save: { saved = $0 })
        XCTAssertFalse(check.isFirstSinceRestart())
        XCTAssertEqual(saved, "one")
        XCTAssertFalse(check.isFirstSinceRestart())
        now = "two"
        XCTAssertTrue(check.isFirstSinceRestart())
        XCTAssertFalse(check.isFirstSinceRestart())
        now = nil
        XCTAssertFalse(check.isFirstSinceRestart())
        XCTAssertEqual(saved, "two")
    }

    func testMacOSNamesTheCurrentStart() throws {
        let start = try XCTUnwrap(RestartCheck.currentStart())
        XCTAssertNotNil(UUID(uuidString: start), start)
        XCTAssertEqual(start, RestartCheck.currentStart())
    }

    func testItClosesByItselfWhenEveryAppIsOpen() {
        var closed = 0
        let question = RestartQuestion(apps: apps(3), open: { XCTFail("Nobody asked for that") }) { closed += 1 }
        question.update(apps(2))
        XCTAssertEqual(question.model.apps.count, 2)
        XCTAssertEqual(closed, 0)
        question.update([])
        XCTAssertEqual(closed, 1)
    }

    func testTheQuestionFits() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for dark in [false, true] {
            for count in [1, 4, 10] {
                let question = RestartQuestion(apps: apps(count), open: {}) {}
                question.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                RunLoop.main.run(until: Date().addingTimeInterval(0.15))
                let view = try XCTUnwrap(question.contentView?.superview)
                XCTAssertLessThan(view.bounds.height, 460)
                XCTAssertEqual(question.contentView!.fittingSize, question.contentView!.frame.size)
                let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
                                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                bitmap.size = view.bounds.size
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("restart-\(count)-\(dark ? "dark" : "light").png"))
                XCTAssertFalse(question.isVisible)
            }
        }
    }
}
