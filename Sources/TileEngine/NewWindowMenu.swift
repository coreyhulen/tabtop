// SPDX-License-Identifier: MIT

enum NewWindowMenu {
    struct Item<Element> {
        let element: Element
        let title: String
        let key: String?
        let modifiers: Int
        let isEnabled: Bool
        let children: () -> [Item]
    }

    private static let title = "New Window"

    static func find<Element>(in items: [Item<Element>]) -> Item<Element>? {
        for item in items where item.isEnabled && item.title.hasPrefix(title) {
            let inside = item.children()
            if inside.isEmpty {
                if item.title == title || item.key == "N" && item.modifiers == 0 { return item }
            } else if let main = inside.first(where: { $0.isEnabled && $0.key == "N" && $0.modifiers == 0 && $0.children().isEmpty }) {
                return main
            }
        }
        return nil
    }
}
