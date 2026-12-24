// SPDX-License-Identifier: MIT

import AppKit
import TileCore

final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, checked: Bool = false, enabled: Bool = true, _ run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        isEnabled = enabled
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}

extension NSMenu {
    static func make(_ title: String = "", _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        items.forEach(menu.addItem)
        return menu
    }
}

extension NSMenuItem {
    static func note(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}

func submenu(_ title: String, enabled: Bool = true, _ items: [NSMenuItem]) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.submenu = .make(title, items)
    item.isEnabled = enabled && !items.isEmpty
    return item
}

final class LateMenu: NSMenu, NSMenuDelegate {
    private var makeItems: (() -> [NSMenuItem])?

    init(_ title: String, _ makeItems: @escaping () -> [NSMenuItem]) {
        self.makeItems = makeItems
        super.init(title: title)
        autoenablesItems = false
        delegate = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    func menuNeedsUpdate(_ menu: NSMenu) {
        makeItems?().forEach(addItem)
        makeItems = nil
    }
}

struct MenuApp {
    let bundleID: String
    let name: String
    var window: WindowID?
}

struct MenuWindow {
    let id: WindowID
    let app: String
    let label: String

    static func labels(_ windows: [(id: WindowID, app: String, title: String?)]) -> [MenuWindow] {
        windows.map { window in
            let same = windows.filter { $0.app == window.app }.map(\.id).sorted()
            let number = same.count > 1 ? " \(same.firstIndex(of: window.id)! + 1)" : ""
            let title = window.title.flatMap { $0.isEmpty || $0 == window.app ? nil : $0.count > 50 ? $0.prefix(49) + "…" : $0 }
            return MenuWindow(id: window.id, app: window.app, label: window.app + number + (title.map { ": \($0)" } ?? ""))
        }
    }
}

extension TabColor {
    var dot: NSImage? {
        guard custom != nil else {
            return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(paletteColors: [nsColor]))
        }
        let color = nsColor
        return NSImage(size: NSSize(width: 15, height: 15), flipped: false) { area in
            let circle = NSBezierPath(ovalIn: area.insetBy(dx: 1.5, dy: 1.5))
            color.setFill()
            circle.fill()
            NSColor.secondaryLabelColor.setStroke()
            circle.lineWidth = 0.5
            circle.stroke()
            return true
        }
    }

    var title: String { custom?.hex ?? name.capitalized }
}

enum ItemLook {
    static func image(for icon: String) -> NSImage? {
        guard IconCatalog.isEmoji(icon) else { return NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        let text = NSAttributedString(string: icon, attributes: [.font: NSFont.systemFont(ofSize: 13)])
        return NSImage(size: text.size(), flipped: false) { area in
            text.draw(in: area)
            return true
        }
    }

    static func colorItems(current: TabColor?, recent: [TabColor], allowsNone: Bool = false, pick: @escaping () -> Void,
                           set: @escaping (TabColor?) -> Void) -> [NSMenuItem] {
        func item(_ color: TabColor) -> NSMenuItem {
            let item = ActionItem(color.title, checked: current == color) { set(color) }
            item.image = color.dot
            return item
        }
        let customs = current.map { $0.custom == nil || recent.contains($0) ? recent : [$0] + recent } ?? recent
        return (allowsNone ? [ActionItem("None", checked: current == nil) { set(nil) }] : [])
            + TabColor.allCases.map(item)
            + [.separator()] + customs.map(item) + [ActionItem("Custom Color…", pick)]
    }

    static func iconItems(none: String, current: String?, more: @escaping () -> Void, set: @escaping (String?) -> Void) -> [NSMenuItem] {
        func item(_ title: String, _ icon: String) -> NSMenuItem {
            let item = ActionItem(title, checked: current == icon) { set(icon) }
            item.image = image(for: icon)
            return item
        }
        let other = current.flatMap { icon in IconCatalog.common.contains { $0.symbol == icon } ? nil : icon }
        return [ActionItem(none, checked: current == nil) { set(nil) }]
            + (other.map { [item(IconCatalog.isEmoji($0) ? "Emoji" : $0, $0)] } ?? [])
            + IconCatalog.common.map { item($0.name, $0.symbol) } + [.separator(), ActionItem("More Icons…", more)]
    }
}

struct GroupMenuBuilder {
    let workspaces: Workspaces
    let group: TabGroup
    let displayNames: [(id: DisplayID, name: String)]
    let act: (Action) -> Void
    let rename: () -> Void
    let pickColor: () -> Void
    let pickIcon: () -> Void

    static func title(of group: TabGroup, in workspaces: Workspaces) -> String {
        let count = workspaces.members(of: group.id).count
        return group.name.isEmpty ? "Unnamed (\(count) \(count == 1 ? "tab" : "tabs"))" : group.name
    }

    func build() -> NSMenu {
        let id = group.id
        let home = workspaces.members(of: id).first.flatMap { workspaces.strip(holding: $0)?.display }
        var items: [NSMenuItem] = [
            ActionItem("Rename Group…", rename),
            submenu("Color", ItemLook.colorItems(current: group.color, recent: workspaces.settings.recentColors, pick: pickColor) { color in
                if let color { act(.colorGroup(id, color)) }
            }),
            submenu("Icon", ItemLook.iconItems(none: "No Icon", current: group.icon, more: pickIcon) { icon in
                act(.iconGroup(id, icon))
            }),
            ActionItem("New Tab in Group") { act(.newTabInGroup(id)) },
            ActionItem(group.isCollapsed ? "Expand Group" : "Collapse Group") { act(.collapseGroup(id, !group.isCollapsed)) },
        ]
        if displayNames.count > 1 {
            items.append(submenu("Move Group to Display", displayNames.map { display in
                ActionItem(display.name, checked: display.id == home, enabled: display.id != home) {
                    act(.sendGroup(id, to: display.id))
                }
            }))
        }
        items += [
            .separator(),
            ActionItem("Ungroup") { act(.ungroup(id)) },
            ActionItem("Close Group") { act(.closeGroup(id)) },
        ]
        return .make("", items)
    }
}

struct TabMenuBuilder {
    let desk: Desk
    let tab: Tab
    let displayNames: [(id: DisplayID, name: String)]
    let currentApp: MenuApp?
    let windows: () -> [MenuWindow]
    let act: (Action) -> Void
    let editLayout: () -> Void
    let newGroup: () -> Void

    private var workspaces: Workspaces { desk.workspaces }

    func build() -> NSMenu {
        let id = tab.id
        let strip = workspaces.strip(holding: id)
        let count = strip?.tabs.count ?? 1
        let index = strip?.index(of: id) ?? 0
        var items: [NSMenuItem] = [
            ActionItem("Edit Layout…", editLayout),
            .separator(),
            ActionItem("New Tab to the Right") { act(.newTab(after: id)) },
            ActionItem("Duplicate") { act(.newTab(after: id, copying: id)) },
        ]
        if displayNames.count > 1 {
            items.append(submenu("Move to Display", displayNames.map { display in
                ActionItem(display.name, checked: display.id == strip?.display, enabled: display.id != strip?.display) {
                    act(.sendTab(id, to: display.id))
                }
            }))
        }
        items += groupItems()
        items += [.separator(), fillScreen(), bringToFront()]
        if let app = currentApp {
            if let window = app.window {
                let slot = workspaces.slot(of: window)?.slot
                let isHere = slot?.tab == id
                items.append(ActionItem("Always Open This \(app.name) Window Here", checked: isHere) {
                    if isHere, let slot { act(.removeRule(.window(app.bundleID, number: slot.number))) } else { act(.assignWindow(window, to: id)) }
                })
            }
            let allHere = workspaces.appRules[app.bundleID] == id
            items.append(ActionItem("Always Open All \(app.name) Windows Here", checked: allHere) {
                act(allHere ? .unassignApp(app.bundleID) : .assignApp(app.bundleID, to: id))
            })
        }
        items += [
            .separator(),
            ActionItem("Close Tab", enabled: count > 1) { act(.closeTab(id)) },
            ActionItem("Close Other Tabs", enabled: count > 1) { act(.closeOtherTabs(id)) },
            ActionItem("Close Tabs to the Right", enabled: index < count - 1) { act(.closeTabsToRight(id)) },
        ]
        return .make("", items)
    }

    private func fillScreen() -> NSMenuItem {
        let shown = desk.focusedWindow.flatMap { workspaces.windows[$0] == tab.id ? $0 : nil }
        let window = workspaces.layout(of: tab.id).filled ?? shown ?? workspaces.mostRecent(in: tab.id)
        let isFilled = window.map(desk.isFilling) ?? false
        let canFill = window.map(desk.canFill) ?? false
        return ActionItem("Fill Screen", checked: isFilled, enabled: canFill) { if let window { act(.fillScreen(window, !isFilled)) } }
    }

    private func bringToFront() -> NSMenuItem {
        let item = NSMenuItem(title: "Bring to Front", action: nil, keyEquivalent: "")
        item.submenu = LateMenu("Bring to Front") { windows().map { window in ActionItem(window.label) { act(.focusWindow(window.id)) } } }
        item.isEnabled = !workspaces.windows(in: tab.id).filter { desk.records[$0] != nil }.isEmpty
        return item
    }

    private func groupItems() -> [NSMenuItem] {
        let id = tab.id
        var items: [NSMenuItem] = [ActionItem("Add Tab to New Group", newGroup)]
        let others = displayNames.flatMap { workspaces.groups(on: $0.id) }.filter { $0.id != tab.group }
        items.append(submenu("Add Tab to Group", others.map { group in
            let item = ActionItem(GroupMenuBuilder.title(of: group, in: workspaces)) { act(.joinGroup(id, group.id)) }
            item.image = group.color.dot
            return item
        }))
        if tab.group != nil { items.append(ActionItem("Remove from Group") { act(.leaveGroup(id)) }) }
        return items
    }
}
