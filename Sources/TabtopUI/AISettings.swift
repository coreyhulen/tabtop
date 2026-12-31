// SPDX-License-Identifier: MIT

import SwiftUI
import TabtopControl
import TileCore

struct AISettings: View {
    @ObservedObject var model: SettingsModel

    private var guide: AIGuide { AISetup.guide(for: model.aiApp, command: model.state.command) }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: model.setting(\.allowsAI, SettingChange.allowsAI)) {
                    Text("Let AI apps read and arrange your tabs")
                    Text(AISetup.summary)
                }
            } footer: { SectionNote(AISetup.shared) }
            Section {
                Picker("App", selection: $model.aiApp) { ForEach(AIApp.allCases) { Text($0.name).tag($0) } }
                status
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { row("\($0.offset + 1).", $0.element) }
                if AISetup.isTemporary(model.state.command) {
                    Label("macOS is running Tabtop from a temporary place. Move Tabtop to Applications and open it again before you copy anything.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            } header: { Text("Connect an AI app") } footer: {
                SectionNote(model.aiApp == .grokBot ? guide.notes.joined(separator: "\n") : ([AISetup.movingNote] + guide.notes + [AISetup.cloudNote]).joined(separator: "\n"))
            }
            Section("Check it worked") {
                ForEach(Array(guide.check.enumerated()), id: \.offset) { row(nil, $0.element) }
                row(nil, .init("Then ask this.", copy: guide.ask))
            }
            Section {
                ForEach(Array(guide.remove.enumerated()), id: \.offset) { row(nil, $0.element) }
                LabeledContent("Official instructions") { Button("Open Page") { model.act(.openLink(guide.link)) }.help(guide.link.address) }
            } header: { Text("Remove it") }
            Section {
                Toggle(isOn: model.setting(\.sharesTitlesWithAI, SettingChange.sharesTitlesWithAI)) {
                    Text("Share window titles with AI apps")
                    Text("Also the web pages you chose for Chrome windows.")
                }
                Toggle(isOn: model.setting(\.letsAIChangeProtected, SettingChange.letsAIChangeProtected)) {
                    Text("Let AI apps change these")
                    Text("Shortcuts, web pages for Chrome windows, open at login, sharing titles, showing names in recordings, the whole setup, installing the command, updating or quitting Tabtop, and undoing past your own changes.")
                }
            } header: { Text("What AI apps may do") }.disabled(!model.state.settings.allowsAI)
            changes
        }.formStyle(.grouped).id(model.aiApp)
    }

    @ViewBuilder private var status: some View {
        if model.aiApp == .grokBot {
            LabeledContent("Connection") { Text("Uses the tabtop command instead").foregroundStyle(.secondary) }
        } else if case .connected(let name, let date, let hasMoved) = model.state.connections[model.aiApp] ?? .waiting {
            LabeledContent {
                Label("Last connected \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } label: {
                Text("Connection")
                Text("It calls itself \(name).").lineLimit(1)
            }
            if hasMoved {
                Label("Tabtop has moved since then, so the old setup no longer works. Remove it, then do these steps again.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        } else {
            LabeledContent("Connection") { Label("Waiting for the first connection", systemImage: "clock").foregroundStyle(.secondary) }
        }
    }

    private func row(_ number: String?, _ step: AIGuide.Step) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let number { Text(number).monospacedDigit().foregroundStyle(.secondary) }
            VStack(alignment: .leading, spacing: 6) {
                Text(step.text).fixedSize(horizontal: false, vertical: true)
                if let copy = step.copy {
                    Text(copy).font(.system(.caption, design: .monospaced)).textSelection(.enabled).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let copy = step.copy { Button("Copy") { SettingsModel.copy(copy) } }
        }
    }

    private var changes: some View {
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
    }
}
