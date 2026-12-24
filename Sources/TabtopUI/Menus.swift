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

struct TabMenuBuilder {
    let workspaces: Workspaces
    let tab: Tab
    let displayNames: [(id: DisplayID, name: String)]
    let currentApp: MenuApp?
    let apps: [MenuApp]
    let tabNames: [(id: TabID, name: String)]
    let otherApps: [MenuApp]
    let act: (_ name: String, _ change: @escaping (inout Desk) -> Void) -> Void
    let rename: () -> Void
    let addTitleRule: () -> Void

    static let icons: [(name: String, symbol: String)] = [
        ("Star", "star.fill"), ("Home", "house.fill"), ("Work", "briefcase.fill"), ("Code", "chevron.left.forwardslash.chevron.right"),
        ("Terminal", "terminal.fill"), ("Chat", "bubble.left.and.bubble.right.fill"), ("Mail", "envelope.fill"),
        ("Calendar", "calendar"), ("Web", "globe"), ("Notes", "note.text"), ("Book", "book.fill"), ("Music", "music.note"),
        ("Photos", "photo.fill"), ("Video", "play.rectangle.fill"), ("Games", "gamecontroller.fill"), ("Money", "dollarsign.circle.fill"),
        ("Build", "hammer.fill"), ("3D", "cube.fill"), ("Idea", "lightbulb.fill"), ("Heart", "heart.fill"),
    ]

    func build() -> NSMenu {
        let id = tab.id
        if workspaces.isOther(id) { return .make("", otherItems()) }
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
        items.append(submenu("Layout", layoutItems()))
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

    private func otherItems() -> [NSMenuItem] {
        let apps = otherApps.map { app -> NSMenuItem in
            func tabs(_ change: @escaping (inout Desk, TabID) -> Void) -> [NSMenuItem] {
                tabNames.map { target in ActionItem(target.name) { act("rule") { change(&$0, target.id) } } }
            }
            return submenu(app.name, [
                app.window.map { window in submenu("Always Open This Window In", tabs { $0.assignWindow(window, to: $1) }) },
                submenu("Always Open All Windows In", tabs { $0.assignApp(app.bundleID, to: $1) }),
            ].compactMap { $0 })
        }
        return apps + (apps.isEmpty ? [] : [.separator()]) + [submenu("Layout", layoutItems())]
    }

    static let layoutNames: [(kind: LayoutKind, name: String)] = [
        (.even, "Even Columns"), (.widePlusTwo, "Wide Plus Two"), (.grid, "Grid"), (.free, "Free"),
    ]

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
                ActionItem(gap == 0 ? "None" : "\(Int(gap)) Points", checked: layout.gap == gap) { act("gaps") { $0.setGap(gap, of: id) } }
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
        return [ActionItem("None", checked: tab.color == nil) { act("color") { $0.workspaces.setColor(nil, for: id) } }]
            + TabColor.allCases.map { color in
                let item = ActionItem(color.rawValue.capitalized, checked: tab.color == color) {
                    act("color") { $0.workspaces.setColor(color, for: id) }
                }
                item.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(paletteColors: [color.nsColor]))
                return item
            }
    }

    private func iconItems() -> [NSMenuItem] {
        let id = tab.id
        return [ActionItem("Automatic", checked: tab.icon == nil) { act("icon") { $0.workspaces.setIcon(nil, for: id) } }]
            + Self.icons.map { icon in
                let item = ActionItem(icon.name, checked: tab.icon == icon.symbol) {
                    act("icon") { $0.workspaces.setIcon(icon.symbol, for: id) }
                }
                item.image = NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil)
                return item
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
