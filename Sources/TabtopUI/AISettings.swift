import SwiftUI
import TabtopControl
import TileCore

struct AISettings: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Let AI apps read and arrange your tabs", isOn: model.setting(\.allowsAI, SettingChange.allowsAI))
                Toggle("Share window titles with AI apps", isOn: model.setting(\.sharesTitlesWithAI, SettingChange.sharesTitlesWithAI))
                    .disabled(!model.state.settings.allowsAI)
                Toggle("Let AI apps change these: shortcuts, open at login, sharing titles, the whole setup",
                       isOn: model.setting(\.letsAIChangeProtected, SettingChange.letsAIChangeProtected)).disabled(!model.state.settings.allowsAI)
            } footer: {
                SectionNote("AI apps you connect see app names, tab names, rules and window places. Never what is in a window. They cannot open, close or type into anything.")
            }
            Section("Connect an AI app") {
                snippet("Claude Code", "Run this once in Terminal.", AISetup.claudeCode(command: SettingsModel.command.path))
                snippet("Claude Desktop", "Settings > Developer > Edit Config. Add this, then quit and reopen Claude.",
                        AISetup.claudeDesktop(command: SettingsModel.command.path))
            }
            Section {
                if model.state.aiChanges.isEmpty { Text("No changes yet.").foregroundStyle(.secondary) }
                if let problem = model.undoProblem {
                    LabeledContent { Button("Undo Anyway", action: model.undoAnyway) } label: { Text(problem).foregroundStyle(.red) }
                }
                ForEach(model.state.aiChanges) { change in
                    LabeledContent {
                        Button("Undo") { model.undoAIChange(change.id) }
                            .help(change.id == model.state.aiChanges.first?.id ? "Undo this change" : "Undo this change and the ones after it")
                    } label: {
                        Text(change.summary).lineLimit(2).help(change.summary)
                        Text("\(change.client), \(change.date.formatted(date: .omitted, time: .shortened))").lineLimit(1)
                    }
                }
            } header: { Text("Recent changes by AI apps") } footer: {
                SectionNote("Undoing an older change also undoes the ones after it. The list is empty again when Tabtop restarts.")
            }
        }.formStyle(.grouped)
    }

    private func snippet(_ name: String, _ note: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent {
                Button("Copy") { SettingsModel.copy(text) }
            } label: {
                Text(name)
                Text(note)
            }
            Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
