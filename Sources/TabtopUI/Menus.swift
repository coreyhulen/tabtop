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
    let act: (_ name: String, _ change: @escaping (inout Desk) -> Void) -> Void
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
                if let color { act("group color") { $0.workspaces.setGroupColor(color, for: id) } }
            }),
            submenu("Icon", ItemLook.iconItems(none: "No Icon", current: group.icon, more: pickIcon) { icon in
                act("group icon") { $0.workspaces.setGroupIcon(icon, for: id) }
            }),
            ActionItem("New Tab in Group") { act("new tab") { $0.workspaces.addTab(in: id) } },
        ]
        if displayNames.count > 1 {
            items.append(submenu("Move Group to Display", displayNames.map { display in
                ActionItem(display.name, checked: display.id == home, enabled: display.id != home) {
                    act("move group") { $0.workspaces.moveGroup(id, toDisplay: display.id) }
                }
            }))
        }
        items += [
            .separator(),
            ActionItem("Ungroup") { act("ungroup") { $0.workspaces.ungroup(id) } },
            ActionItem("Close Group") { act("close group") { $0.workspaces.closeGroup(id) } },
        ]
        return .make("", items)
    }
}

struct TabMenuBuilder {
    let desk: Desk
    let tab: Tab
    let displayNames: [(id: DisplayID, name: String)]
    let currentApp: MenuApp?
    let apps: [MenuApp]
    let windows: [MenuWindow]
    let act: (_ name: String, _ change: @escaping (inout Desk) -> Void) -> Void
    let bringToFront: (WindowID) -> Void
    let rename: () -> Void
    let nameNewGroup: (GroupID) -> Void
    let addTitleRule: () -> Void
    let pickColor: () -> Void
    let pickIcon: () -> Void

    private var workspaces: Workspaces { desk.workspaces }

    func build() -> NSMenu {
        let id = tab.id
        let strip = workspaces.strip(holding: id)
        let count = strip?.tabs.count ?? 1
        let index = strip?.index(of: id) ?? 0
        var items: [NSMenuItem] = [
            ActionItem("New Tab to the Right") { act("new tab") { $0.workspaces.addTab(after: id) } },
            .separator(),
            ActionItem("Rename…", rename),
        ] + (tab.hasOwnName ? [ActionItem("Use App Names") { act("rename") { $0.workspaces.rename(id, to: "") } }] : []) + [
            submenu("Color", colorItems()),
            submenu("Icon", iconItems()),
            ActionItem("Duplicate") { act("duplicate") { $0.workspaces.addTab(after: id, copying: id) } },
        ]
        if displayNames.count > 1 {
            items.append(submenu("Move to Display", displayNames.map { display in
                ActionItem(display.name, checked: display.id == strip?.display, enabled: display.id != strip?.display) {
                    act("move to display") { $0.workspaces.moveTab(id, toDisplay: display.id) }
                }
            }))
        }
        items += groupItems()
        items.append(submenu("Layout", layoutItems()))
        items += floatItems()
        items += [.separator(), submenu("Assigned Apps", assignmentItems())]
        if let app = currentApp {
            if let window = app.window {
                let slot = workspaces.slot(of: window)?.slot
                let isHere = slot?.tab == id
                items.append(ActionItem("Always Open This \(app.name) Window Here", checked: isHere) {
                    act("rule") {
                        if isHere, let slot { $0.workspaces.removeSlot(slot.number, of: app.bundleID) } else { $0.assignWindow(window, to: id) }
                    }
                })
            }
            let allHere = workspaces.appRules[app.bundleID] == id
            items.append(ActionItem("Always Open All \(app.name) Windows Here", checked: allHere) {
                act("rule") { $0.assignApp(app.bundleID, to: allHere ? nil : id) }
            })
        }
        items += [
            .separator(),
            ActionItem("Close Tab", enabled: count > 1) { act("close tab") { $0.workspaces.close(id) } },
            ActionItem("Close Other Tabs", enabled: count > 1) { act("close others") { $0.workspaces.closeOthers(keeping: id) } },
            ActionItem("Close Tabs to the Right", enabled: index < count - 1) { act("close right") { $0.workspaces.closeToRight(of: id) } },
        ]
        return .make("", items)
    }

    private func groupItems() -> [NSMenuItem] {
        let id = tab.id
        var items: [NSMenuItem] = [ActionItem("Add Tab to New Group") {
            var group: GroupID?
            act("new group") { group = $0.workspaces.addToNewGroup(id) }
            if let group { nameNewGroup(group) }
        }]
        let others = displayNames.flatMap { workspaces.groups(on: $0.id) }.filter { $0.id != tab.group }
        items.append(submenu("Add Tab to Group", others.map { group in
            let item = ActionItem(GroupMenuBuilder.title(of: group, in: workspaces)) { act("group") { $0.workspaces.add(id, to: group.id) } }
            item.image = group.color.dot
            return item
        }))
        if tab.group != nil { items.append(ActionItem("Remove from Group") { act("ungroup tab") { $0.workspaces.removeFromGroup(id) } }) }
        return items
    }

    private func floatItems() -> [NSMenuItem] {
        let list = submenu("Windows", windows.isEmpty ? [] : [NSMenuItem.note("Bring to Front")] + windows.map { window in
            ActionItem(window.label) { bringToFront(window.id) }
        } + [.separator(), .note("Float")] + windows.map { floatItem($0.label, $0.id) })
        guard let last = workspaces.mostRecent(in: tab.id, where: { id in windows.contains { $0.id == id } }),
              let app = windows.first(where: { $0.id == last })?.app, let bundleID = desk.records[last]?.info.bundleID else {
            return [.separator(), list]
        }
        let isFinder = bundleID == Workspaces.finder
        let always = desk.alwaysFloats(last)
        let every = workspaces.floats(.all(bundleID))
        return [
            .separator(),
            floatItem("Float This \(app) Window", last),
            ActionItem("Always Float This \(app) Window", checked: always, enabled: !isFinder) {
                act("rule") { $0.alwaysFloat(last, !always) }
            },
            ActionItem("Always Float All \(app) Windows", checked: every, enabled: !isFinder) {
                act("rule") { $0.setFloats(.all(bundleID), !every) }
            },
            list,
        ]
    }

    private func floatItem(_ title: String, _ id: WindowID) -> NSMenuItem {
        let floats = desk.isFloating(id)
        return ActionItem(title, checked: floats, enabled: desk.canFloat(id)) { act("float") { $0.setFloating(id, !floats) } }
    }

    static let layoutNames: [(kind: LayoutKind, name: String)] = [
        (.even, "Even Columns"), (.widePlusTwo, "Wide Plus Two"), (.grid, "Grid"), (.free, "Free"),
    ]

    static func gapName(_ gap: CGFloat) -> String { gap == 0 ? "None" : "\(Int(gap)) points" }

    private func layoutItems() -> [NSMenuItem] {
        let id = tab.id
        let layout = workspaces.layout(of: id)
        let isTiled = layout.kind != .free
        return Self.layoutNames.map { option in
            ActionItem(option.name, checked: layout.kind == option.kind) { act("layout") { $0.setLayout(option.kind, of: id) } }
        } + [
            .separator(),
            ActionItem("Even Out Sizes", enabled: isTiled) { act("even out") { $0.evenOut(id) } },
            submenu("Gaps", enabled: isTiled, TabLayout.gaps.map { gap in
                ActionItem(Self.gapName(gap), checked: layout.gap == gap) { act("gaps") { $0.setGap(gap, of: id) } }
            }),
            .separator(),
            ActionItem("Tile New Windows", checked: layout.tilesNewWindows, enabled: isTiled) {
                act("layout") { $0.setTilesNewWindows(true, of: id) }
            },
            ActionItem("Float New Windows", checked: !layout.tilesNewWindows, enabled: isTiled) {
                act("layout") { $0.setTilesNewWindows(false, of: id) }
            },
        ]
    }

    private func colorItems() -> [NSMenuItem] {
        let id = tab.id
        return ItemLook.colorItems(current: tab.color, recent: workspaces.settings.recentColors, allowsNone: true, pick: pickColor) { color in
            act("color") { $0.workspaces.setColor(color, for: id) }
        }
    }

    private func iconItems() -> [NSMenuItem] {
        let id = tab.id
        return ItemLook.iconItems(none: "Automatic", current: tab.icon, more: pickIcon) { icon in
            act("icon") { $0.workspaces.setIcon(icon, for: id) }
        }
    }

    private func assignmentItems() -> [NSMenuItem] {
        let id = tab.id
        var items: [NSMenuItem] = apps.map { app in
            let isHere = workspaces.appRules[app.bundleID] == id
            return ActionItem(app.name, checked: isHere) {
                act("rule") { $0.assignApp(app.bundleID, to: isHere ? nil : id) }
            }
        }
        let here = workspaces.assignedApps(to: id)
        let assigned = apps.filter { here.contains($0.bundleID) }
        if !assigned.isEmpty {
            items.append(.separator())
            items.append(submenu("Switch Here When They Open", assigned.map { app in
                let stays = workspaces.stayPut.contains(app.bundleID)
                return ActionItem(app.name, checked: !stays) { act("rule") { $0.workspaces.setStayPut(app.bundleID, !stays) } }
            }))
        }
        items.append(.separator())
        let names = Dictionary(apps.map { ($0.bundleID, $0.name) }) { first, _ in first }
        for bundleID in workspaces.slottedApps {
            for slot in workspaces.slots(for: bundleID) where slot.tab == id {
                items.append(ActionItem("\(names[bundleID] ?? bundleID), window \(slot.number)", checked: true) {
                    act("rule") { $0.workspaces.removeSlot(slot.number, of: bundleID) }
                })
            }
        }
        for rule in workspaces.titleRules where rule.tab == id {
            items.append(ActionItem("\(names[rule.bundleID] ?? rule.bundleID): title contains “\(rule.contains)”", checked: true) {
                act("rule") { $0.workspaces.removeTitleRule(rule) }
            })
        }
        items.append(ActionItem(currentApp.map { "Add Title Rule for \($0.name)…" } ?? "Add Title Rule…",
                                enabled: currentApp != nil, addTitleRule))
        return items
    }
}
