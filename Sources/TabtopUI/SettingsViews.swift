// SPDX-License-Identifier: MIT

import SwiftUI
import TabtopControl
import TileCore

struct SectionNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).foregroundStyle(.secondary).font(.callout).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GeneralSettings: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Open Tabtop at login", isOn: Binding(get: { model.login != .off }, set: model.setLogin))
                if model.login == .needsApproval {
                    LabeledContent("macOS is waiting for you to allow this.") {
                        Button("Open Login Items") { model.act(.openLink(.loginItems)) }
                    }
                }
                if let problem = model.loginProblem { Text(problem).foregroundStyle(.red) }
            }
            Section {
                Picker("Layout", selection: model.setting(\.defaultLayout, SettingChange.defaultLayout)) {
                    ForEach(LayoutKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Gaps", selection: model.setting(\.defaultGap, SettingChange.defaultGap)) {
                    ForEach(TabLayout.gaps, id: \.self) { Text(LayoutKind.gapName($0)).tag($0) }
                }
                LabeledContent("Use these for the tabs you already have") {
                    Button("Apply to All Tabs") { model.act(.applyDefaults) }
                }
            } header: { Text("Defaults for New Tabs") } footer: {
                SectionNote("Every new tab starts with these. To change one tab, use Edit Layout in the Layout section. Other is never arranged.")
            }
            Section {
                Toggle("Switch to an app's tab when it opens", isOn: model.setting(\.switchesToOpenedApps, SettingChange.switchesToOpenedApps))
            } footer: {
                SectionNote("For apps you assigned to a tab. When off, they open in their tab and you stay where you are.")
            }
            Section {
                Toggle("Collapse a tab group when you leave it", isOn: model.setting(\.autoCollapsesGroups, SettingChange.autoCollapsesGroups))
            } footer: {
                SectionNote("Switching to a tab outside the group closes it up behind its label. Click the label to open it again.")
            }
            Section {
                Toggle("Hide tab and group names in recordings and shared screens",
                       isOn: model.setting(\.hidesNamesFromViewers, SettingChange.hidesNamesFromViewers))
            } footer: {
                SectionNote("You still see them. Viewers see gray boxes instead, also in screenshots, and do not see Tabtop's menus, hover text or windows. App icons stay visible. Try a short recording before you rely on it.")
            }
            Section {
                CommandRow(status: model.command, problem: model.commandProblem, install: model.installCommand)
            } header: { Text("Terminal command (optional)") } footer: {
                SectionNote("For people who type commands in Terminal or write scripts. Tabtop works the same without it.")
            }
            Section {
                LabeledContent("Save this setup to a file") { Button("Export…", action: model.exportSetup) }
                LabeledContent("Replace this setup with one from a file") { Button("Import…", action: model.chooseSetup) }
                if let problem = model.setupProblem { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                if model.state.canUndoImport {
                    LabeledContent("The last import replaced your setup.") {
                        Button(model.undoLosesChanges ? "Undo Anyway" : "Undo Import", action: model.undoImport)
                    }
                }
            } header: { Text("Backup") } footer: {
                SectionNote("The file holds tabs, groups, icons, colors, layouts, app rules, shortcuts and settings, including text you typed in title rules. It never holds window titles, window places or the switches for AI apps. Tabtop keeps the last five setups an import replaced.")
            }
        }.formStyle(.grouped)
            .sheet(item: $model.importing) { ImportView(waiting: $0, cancel: model.cancelImport, accept: model.finishImport) }
    }
}

struct CommandRow: View {
    let status: CommandLink.Status
    let problem: String?
    let install: () -> Void

    var body: some View {
        LabeledContent {
            switch status {
            case .missing: Button("Install Command", action: install)
            case .installed: Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .otherCopy, .taken: Text("Not installed")
            }
        } label: {
            Text("Control Tabtop by typing “tabtop” in Terminal")
            Text(explanation).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        if status == .missing, let problem { Text(problem).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
    }

    var explanation: String {
        switch status {
        case .missing: return "For example, “tabtop tab new Email” makes a tab named Email. Install Command adds one small link so that Terminal can find “tabtop”. It replaces nothing."
        case .installed(let link): return "Open a new Terminal window and type “tabtop --help” to see what it can do. To remove the command, delete \(link)."
        case .otherCopy, .taken: return status.problem ?? ""
        }
    }
}

struct ImportView: View {
    let waiting: SettingsModel.WaitingImport
    let cancel: () -> Void
    let accept: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Import this setup?").font(.headline)
                Text(waiting.name).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.padding([.horizontal, .top], 16).padding(.bottom, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if waiting.summary.changes.isEmpty { Text("This is the setup you already have.") }
                    ForEach(waiting.summary.changes) { change in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(change.what).fontWeight(.medium)
                            line("Added", change.added)
                            line("Changed", change.changed)
                            line("Removed", change.removed)
                        }
                    }
                    ForEach(waiting.summary.warnings, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle.fill").fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Text("No window is closed. Your setup is backed up first.").foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button("Import", action: accept).keyboardShortcut(.defaultAction)
            }.padding(12)
        }.frame(width: 560, height: 300)
    }

    @ViewBuilder private func line(_ word: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            Text("\(word) \(names.count): \(SetupSummary.listed(names))").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension String {
    func shortened(to limit: Int) -> String {
        guard count > limit else { return self }
        let half = (limit - 1) / 2
        return prefix(limit - 1 - half) + "…" + suffix(half)
    }
}

struct ShortcutSettings: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Toggle("Flash keyboard shortcuts", isOn: model.setting(\.flashesShortcuts, SettingChange.flashesShortcuts))
                } footer: {
                    SectionNote("When you click a tab, its shortcut shows under it for a moment.")
                }
                Section {
                    SectionNote("Option and a number goes to a tab group, counted from the left. Keep Option down and press another number for a tab in it. "
                        + "Tabs outside groups take the numbers after the last group. While Option and a number is set here, it cannot type symbols such as ¡ or ™ in any app.")
                    ForEach(ShortcutAction.allCases, id: \.self) { action in
                        LabeledContent(action.title) {
                            HStack(spacing: 6) {
                                Button(label(action)) {
                                    if model.recording == action { model.stopRecording() } else { model.startRecording(action) }
                                }.frame(minWidth: 130, alignment: .trailing)
                                Button { model.clear(action) } label: { Image(systemName: "xmark.circle.fill") }
                                    .buttonStyle(.borderless).help("Clear this shortcut")
                                    .disabled(model.state.settings.shortcuts[action] == nil)
                            }
                        }
                    }
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                if let problem = model.shortcutProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Click a shortcut, then press the new keys. Esc cancels.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Restore Defaults", action: model.restoreShortcuts).disabled(model.state.settings.shortcuts.areStandard)
            }.padding(12)
        }.onDisappear(perform: model.stopRecording)
    }

    private func label(_ action: ShortcutAction) -> String {
        model.recording == action ? "Press keys…" : model.state.settings.shortcuts[action]?.label ?? "None"
    }
}

struct AboutSettings: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: TabtopIcon.image(size: 64)).accessibilityHidden(true)
                    Text("Tabtop").font(.title2.bold())
                }
                LabeledContent("Version", value: AppInfo.version)
                LabeledContent("Commit", value: AppInfo.commit)
                LabeledContent("Made by", value: About.author)
                LabeledContent("License", value: About.license)
            } footer: {
                SectionNote(About.disclaimer)
            }
            Section {
                LabeledContent(model.updateProblem ?? model.state.update.text) { updateButton }
                Toggle("Check for updates every day", isOn: model.setting(\.checksForUpdates, SettingChange.checksForUpdates))
                Toggle("Include pre-releases", isOn: model.setting(\.includesPrereleases, SettingChange.includesPrereleases))
            } footer: {
                SectionNote("A check asks GitHub for the latest version number and sends nothing about you or your windows. Tabtop goes online for nothing else, and installs an update only when you choose to. Pre-releases come out earlier and are less tested.")
            }
            Section {
                LabeledContent("Accessibility") {
                    Label(model.hasAccess ? "Allowed" : "Not allowed",
                          systemImage: model.hasAccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.hasAccess ? .green : .orange)
                    Button("Open") { model.act(.openLink(.accessibility)) }
                }
            }
            Section {
                LabeledContent("Quitting puts every window back where it was.") {
                    Button("Quit Tabtop") { model.act(.quit) }
                }
            }
        }.formStyle(.grouped)
    }

    @ViewBuilder private var updateButton: some View {
        switch model.state.update {
        case .available: Button("Install and Restart", action: model.installUpdate)
        case .checking, .installing: ProgressView().controlSize(.small)
        default: Button("Check Now", action: model.checkForUpdates)
        }
    }
}

enum AppInfo {
    private static func info(_ key: String) -> String? { Bundle.main.object(forInfoDictionaryKey: key) as? String }
    static var version: String { info("CFBundleShortVersionString") ?? "Development build" }
    static var commit: String { info("TabtopCommit") ?? "Unknown" }
}
