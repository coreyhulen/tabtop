// SPDX-License-Identifier: MIT

import XCTest
@testable import TabtopControl
@testable import TileCore

final class LayoutEditorControlTests: AITestCase {
    private var places: [[WindowID]] { host.desk.preview(of: id(1))!.places }

    func testTheEditorOpensForANormalTabOnly() {
        ok("tab", "new", "Two")
        ok("layout", "edit", "2")
        guard case .openLayoutEditor(let tab)? = host.outside.last else { return XCTFail("It did not open") }
        XCTAssertEqual(tab, id(2))
        XCTAssertNotNil(run("layout", "edit", "other").error)
        ok("layout", "close-editor")
        XCTAssertEqual(host.outside.last?.kind, .closeLayoutEditor)
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, id(1))
    }

    func testEveryLayoutCanBePickedByCommandAndTool() {
        for kind in LayoutKind.allCases {
            ok("layout", "set", "even")
            ok("layout", "set", kind.word)
            XCTAssertEqual(ok("layout", "get")["layout"]?.string, kind.word)
            ok("layout", "set", "even")
            done("apply_layout", ["tabs": [["tab": 1, "layout": .string(kind.word)]]])
            XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).kind, kind)
        }
    }

    func testAnAreaCanBeLeftEmptyByCommandAndTool() {
        ok("window", "float", "2")
        ok("window", "float", "3")
        ok("layout", "set", "50-50")
        ok("layout", "order", "empty", "1")
        XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).slots, [[], [1]])
        done("edit_layout", ["operation": "order", "windows": [1]])
        XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).slots, [[1], []])
        done("apply_layout", ["tabs": [["tab": 1, "windows": [[], 1]]]])
        XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).slots, [[], [1]])
        ok("layout", "set", "even")
        XCTAssertNotNil(run("layout", "order", "empty", "1").error)
    }

    func testStacksCanBeMadeByCommandAndToolAndUndoneInOneStep() {
        ok("layout", "set", "50-50")
        ok("layout", "order", "3", "1+2")
        XCTAssertEqual(places, [[3], [1, 2]])
        XCTAssertNotNil(run("layout", "order", "1", "2+1").error)
        XCTAssertNotNil(run("layout", "order", "1+").error)
        XCTAssertEqual(places, [[3], [1, 2]])

        let input: JSONValue = ["tabs": [["tab": 1, "layout": "large-left", "windows": [[1, 3], 2], "widths": [60, 40]]]]
        var dry = input.fields!
        dry["dry_run"] = true
        done("apply_layout", .object(dry))
        XCTAssertEqual(places, [[3], [1, 2]])
        done("apply_layout", input)
        XCTAssertEqual(places, [[1, 3], [2]])
        XCTAssertEqual(host.desk.preview(of: id(1))!.columns[0], 0.6, accuracy: 0.001)
        done("undo", .object([:]))
        XCTAssertEqual(places, [[3], [1, 2]])
        XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).kind, .halves)
        XCTAssertNotNil(use("apply_layout", ["tabs": [["tab": 1, "windows": [[1, 2], 2]]]]).error)
    }

    func testSetupsKeepTheNewLayouts() throws {
        for (word, kind) in [("large-right", LayoutKind.largeRight), ("split-right", .splitRight), ("split-left", .splitLeft)] {
            ok("layout", "set", word)
            let text = try host.desk.config.encoded()
            ok("layout", "set", "even")
            ok("config", "import", text)
            XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).kind, kind)
        }
    }

    func testAnAIAppCanSetTheSplitLayouts() {
        for (word, kind) in [("split-right", LayoutKind.splitRight), ("split-left", .splitLeft)] {
            done("apply_layout", ["tabs": [["tab": 1, "layout": .string(word)]]])
            XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).kind, kind)
        }
    }
}
