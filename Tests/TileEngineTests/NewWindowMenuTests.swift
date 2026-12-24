// SPDX-License-Identifier: MIT

import XCTest
@testable import TileEngine

final class NewWindowMenuTests: XCTestCase {
    private typealias Item = NewWindowMenu.Item<Int>

    private func item(_ element: Int, _ title: String, key: String? = nil, modifiers: Int = 0, enabled: Bool = true,
                      _ children: [Item] = []) -> Item {
        Item(element: element, title: title, key: key, modifiers: modifiers, isEnabled: enabled) { children }
    }

    func testFindsAPlainItem() {
        XCTAssertEqual(NewWindowMenu.find(in: [item(1, "New Tab", key: "T"), item(2, "New Window", key: "N")])?.element, 2)
    }

    func testFindsTheDefaultProfileInsideASubmenu() {
        let profiles = [item(3, "New Window with Profile - Basic", key: "N"), item(4, "Homebrew")]
        XCTAssertEqual(NewWindowMenu.find(in: [item(2, "New Window", profiles)])?.element, 3)
    }

    func testIgnoresOtherAndDisabledItems() {
        XCTAssertNil(NewWindowMenu.find(in: [item(1, "New Incognito Window", key: "N", modifiers: 1),
                                             item(2, "New Window", key: "N", enabled: false), item(3, "New Message", key: "N")]))
    }
}
