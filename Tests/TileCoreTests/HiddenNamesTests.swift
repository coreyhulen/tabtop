// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation
@testable import TileCore
import XCTest

final class HiddenNamesTests: XCTestCase {
    private func emptyDesk() -> Desk {
        let area = CGRect(x: 0, y: 0, width: 1512, height: 982)
        return Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()])
    }

    func testNamesAreHiddenByDefaultAlsoInFilesFromOlderVersions() throws {
        XCTAssertTrue(Preferences().hidesNamesFromViewers)
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).hidesNamesFromViewers)
    }

    func testTheChoiceIsSaved() throws {
        var desk = emptyDesk()
        try desk.perform(.change(.hidesNamesFromViewers(false)))
        let saved = try JSONEncoder().encode(desk.workspaces.settings)
        XCTAssertFalse(try JSONDecoder().decode(Preferences.self, from: saved).hidesNamesFromViewers)
    }

    func testAnImportedSetupNeverChangesTheChoice() throws {
        var showing = emptyDesk()
        try showing.perform(.change(.hidesNamesFromViewers(false)))
        XCTAssertFalse(try showing.config.encoded().lowercased().contains("viewers"))
        var hiding = emptyDesk()
        try hiding.perform(.applyConfig(showing.config))
        XCTAssertTrue(hiding.workspaces.settings.hidesNamesFromViewers)
        try showing.perform(.applyConfig(hiding.config))
        XCTAssertFalse(showing.workspaces.settings.hidesNamesFromViewers)
    }
}
