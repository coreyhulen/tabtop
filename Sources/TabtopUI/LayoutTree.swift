// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI
import TileCore

struct LayoutTree: Equatable, Identifiable {
    struct TabRow: Equatable, Identifiable {
        let id: TabID
        let name: String
        let icon: String?
        let appIcon: NSImage?
    }

    struct GroupRow: Equatable {
        let id: GroupID
        let name: String
        let icon: String?
        var tabs: [TabRow]
    }

    enum Entry: Equatable, Identifiable {
        case group(GroupRow), tab(TabRow)

        var id: UUID {
            switch self {
            case .group(let group): return group.id
            case .tab(let tab): return tab.id
            }
        }
    }

    let id: DisplayID
    let name: String
    let entries: [Entry]

    static func all(in workspaces: Workspaces, displayName: (DisplayID) -> String, look: (TileCore.Tab) -> (name: String, icon: NSImage?)) -> [LayoutTree] {
        workspaces.strips.map { strip in
            var entries: [Entry] = []
            for tab in strip.tabs {
                let shown = look(tab)
                let row = TabRow(id: tab.id, name: shown.name, icon: tab.icon, appIcon: shown.icon)
                guard let group = workspaces.group(of: tab.id) else {
                    entries.append(.tab(row))
                    continue
                }
                if case .group(var last)? = entries.last, last.id == group.id {
                    last.tabs.append(row)
                    entries[entries.count - 1] = .group(last)
                } else {
                    entries.append(.group(GroupRow(id: group.id, name: GroupMenuBuilder.title(of: group, in: workspaces), icon: group.icon, tabs: [row])))
                }
            }
            return LayoutTree(id: strip.display, name: displayName(strip.display), entries: entries)
        }
    }
}

struct LayoutSettings: View {
    @ObservedObject var model: SettingsModel
    @State private var closed: Set<GroupID> = []

    var body: some View {
        Form {
            ForEach(model.state.displays) { display in
                Section {
                    ForEach(display.entries) { entry in
                        switch entry {
                        case .tab(let tab): LayoutTabRow(model: model, tab: tab)
                        case .group(let group): row(group)
                        }
                    }
                } header: { Text(model.state.displays.count > 1 ? display.name : "Tab Groups and Tabs") }
            }
            if !model.appsWithATab.isEmpty {
                Section {
                    ForEach(model.appsWithATab) { row in
                        let look = model.look(row.rule.bundleID)
                        Toggle(isOn: Binding(get: { row.opensAfterRestart }, set: { model.act(.openAfterRestart(row.rule.bundleID, $0)) })) {
                            Label { Text(look.name).lineLimit(1) } icon: { RowIcon(image: look.icon) }
                        }
                    }
                    if model.showsChromePages {
                        Toggle("Also open Chrome's pages again", isOn: model.setting(\.reopensChromePages, SettingChange.reopensChromePages))
                        if model.state.settings.reopensChromePages {
                            LabeledContent("Tabtop must be allowed to control Chrome") { Button("Open Automation Settings") { model.act(.openLink(.automation)) } }
                        }
                    }
                } header: { Text("Open After a Restart") } footer: {
                    SectionNote("When your Mac restarts, Tabtop asks once and then opens these apps in their tabs."
                        + (model.login == .off ? " For that, turn on “Open Tabtop at login” in General." : "")
                        + (model.showsChromePages ? " For Chrome's pages, give each Chrome window a number in the layout editor. Tabtop saves their web addresses on this Mac, never those of Incognito windows." : ""))
                }
            }
            if !model.floatingEverywhere.isEmpty {
                Section {
                    ForEach(model.floatingEverywhere) { rule in
                        LabeledContent {
                            Button("Remove") { model.act(.removeRule(rule.rule)) }.accessibilityLabel("Remove the rule for \(model.look(rule.rule.bundleID).name)")
                        } label: {
                            Label { Text(model.look(rule.rule.bundleID).name).lineLimit(1) } icon: { RowIcon(image: model.look(rule.rule.bundleID).icon) }
                        }
                    }
                } header: { Text("Always Float, in Any Tab") }
            }
        }.formStyle(.grouped)
    }

    private func row(_ group: LayoutTree.GroupRow) -> some View {
        DisclosureGroup(isExpanded: Binding(get: { !closed.contains(group.id) }, set: { if $0 { closed.remove(group.id) } else { closed.insert(group.id) } })) {
            ForEach(group.tabs) { LayoutTabRow(model: model, tab: $0).padding(.leading, 20) }
        } label: {
            HStack(spacing: 5) {
                if let icon = group.icon.flatMap(ItemLook.image) { Image(nsImage: icon).renderingMode(icon.isTemplate ? .template : .original) }
                Text(group.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            }
            .help(group.name)
        }
    }
}

struct RowIcon: View {
    let image: NSImage?

    var body: some View { (image.map(Image.init(nsImage:)) ?? Image(systemName: "macwindow")).resizable().scaledToFit().frame(width: 18, height: 18) }
}

struct LayoutTabRow: View {
    @ObservedObject var model: SettingsModel
    let tab: LayoutTree.TabRow

    var body: some View {
        let opens = model.opens(in: tab.id)
        HStack(spacing: 8) {
            RowIcon(image: tab.icon.flatMap(ItemLook.image) ?? tab.appIcon)
            VStack(alignment: .leading, spacing: 2) {
                Text(tab.name).lineLimit(1).truncationMode(.middle).help(tab.name)
                if !opens.isEmpty {
                    Text(opens.joined(separator: ", "))
                        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(opens.joined(separator: "\n"))
                }
            }
            Spacer(minLength: 8)
            Button("Edit Layout…") { model.act(.openLayoutEditor(tab.id)) }.accessibilityLabel("Edit the layout of \(tab.name)")
        }
    }
}
