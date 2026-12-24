// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI

final class IconPickerModel: ObservableObject {
    enum Kind: String, CaseIterable { case symbols = "Symbols", emoji = "Emoji" }

    struct Section: Identifiable, Equatable {
        let id: String
        let choices: [IconChoice]
    }

    @Published var catalog = IconCatalog()
    @Published var kind = Kind.symbols
    @Published var text = ""
    @Published var current: String?
    var pick: (String) -> Void = { _ in }

    var sections: [Section] {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            return [Section(id: kind.rawValue, choices: kind == .symbols ? catalog.symbols : catalog.emoji)]
        }
        if let typed = IconCatalog.typedEmoji(text) { return [Section(id: Kind.emoji.rawValue, choices: [typed])] }
        let symbols = Section(id: Kind.symbols.rawValue, choices: IconCatalog.matching(text, in: catalog.symbols))
        let emoji = Section(id: Kind.emoji.rawValue, choices: IconCatalog.matching(text, in: catalog.emoji))
        return (kind == .symbols ? [symbols, emoji] : [emoji, symbols]).filter { !$0.choices.isEmpty }
    }

    func pickFirst() {
        guard !text.isEmpty, let first = sections.first?.choices.first else { return }
        pick(first.icon)
    }
}

struct IconPickerView: View {
    @ObservedObject var model: IconPickerModel
    @FocusState private var isSearching: Bool

    var body: some View {
        let sections = model.sections
        VStack(spacing: 10) {
            TextField("Search icons, or type an emoji", text: $model.text)
                .textFieldStyle(.roundedBorder).focused($isSearching).onSubmit(model.pickFirst)
            Picker("Show", selection: $model.kind) {
                ForEach(IconPickerModel.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                    ForEach(sections) { section in
                        SwiftUI.Section {
                            ForEach(section.choices) { button($0) }
                        } header: {
                            if sections.count > 1 {
                                Text(section.id).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .overlay { if sections.isEmpty { Text("No icons found").foregroundStyle(.secondary) } }
        }
        .padding(14)
        .onAppear { isSearching = true }
    }

    private func button(_ choice: IconChoice) -> some View {
        Button { model.pick(choice.icon) } label: {
            Group {
                if IconCatalog.isEmoji(choice.icon) { Text(choice.icon) } else { Image(systemName: choice.icon) }
            }
            .font(.system(size: 17)).frame(width: 36, height: 32)
            .background(choice.icon == model.current ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(choice.words).accessibilityLabel(choice.icon)
    }
}

final class IconPicker: NSPanel, NSWindowDelegate {
    let model = IconPickerModel()
    private var onClose: () -> Void = {}

    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 400, height: 440), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        title = "Choose an Icon"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        animationBehavior = .none
        delegate = self
        let content = NSHostingView(rootView: IconPickerView(model: model))
        content.sizingOptions = []
        contentView = content
        DispatchQueue.global(qos: .userInitiated).async { [weak model] in
            let catalog = IconCatalog.load()
            DispatchQueue.main.async { model?.catalog = catalog }
        }
    }

    func choose(current: String?, on screen: NSScreen?, onClose: @escaping () -> Void, pick: @escaping (String) -> Void) {
        prepare(current: current, onClose: onClose, pick: pick)
        if let area = screen?.visibleFrame {
            setFrameOrigin(CGPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
        }
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    func prepare(current: String?, onClose: @escaping () -> Void, pick: @escaping (String) -> Void) {
        model.text = ""
        model.current = current
        self.onClose = onClose
        model.pick = { [weak self] icon in
            pick(icon)
            self?.close()
        }
    }

    override func cancelOperation(_ sender: Any?) { close() }

    func windowWillClose(_ notification: Notification) {
        let closed = onClose
        onClose = {}
        closed()
    }
}
