// SPDX-License-Identifier: MIT

import SwiftUI
import TileCore

private extension View {
    func dragsWindow(_ window: WindowID, in model: LayoutEditorModel, isOn: Bool) -> some View {
        gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(LayoutBoard.space))
            .onChanged { model.drag(window, to: $0.location) }
            .onEnded { model.endDrag(at: $0.location) }, including: isOn ? .all : .subviews)
    }

    func dragsRule(_ rule: LayoutEditorModel.Rule, in model: LayoutEditorModel) -> some View {
        opacity(model.drag?.rule == rule.rule ? 0.35 : 1)
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named(LayoutBoard.space))
                .onChanged { model.drag(rule, to: $0.location) }
                .onEnded { model.endDrag(at: $0.location) }, including: model.canMove(rule) ? .all : .subviews)
    }
}

private extension Side {
    init?(_ key: KeyEquivalent) {
        switch key {
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .upArrow: self = .up
        case .downArrow: self = .down
        default: return nil
        }
    }

    var word: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .up: return "Up"
        case .down: return "Down"
        }
    }
}

struct LayoutChoices: View {
    static let perRow = 8
    @ObservedObject var model: LayoutEditorModel
    @FocusState private var isFocused: Bool

    var body: some View {
        let kinds = LayoutKind.allCases
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(stride(from: 0, to: kinds.count, by: Self.perRow)), id: \.self) { start in
                HStack(spacing: 5) { ForEach(kinds[start..<min(start + Self.perRow, kinds.count)], id: \.self, content: button) }
            }
        }
        .focusable().focused($isFocused).focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat]) { press in
            guard let side = Side(press.key) else { return .ignored }
            model.step(side)
            return .handled
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Layout")
    }

    private func button(_ kind: LayoutKind) -> some View {
        let isChosen = model.preview.kind == kind
        return Button { model.choose(kind) } label: {
            VStack(spacing: 3) {
                LayoutPicture(kind: kind, isChosen: isChosen).frame(width: 46, height: 29)
                Text(kind.caption).font(.system(size: 10)).foregroundStyle(isChosen ? .primary : .secondary).lineLimit(1)
            }
            .frame(width: 74, height: 50)
            .background(isChosen ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                if isChosen { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.accentColor, lineWidth: isFocused ? 2.5 : 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("\(kind.title): \(kind.explanation)")
        .accessibilityLabel(kind.title).accessibilityHint(kind.explanation).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

struct LayoutPicture: View {
    let kind: LayoutKind
    let isChosen: Bool

    var body: some View {
        Canvas { context, size in
            let color = isChosen ? Color.accentColor : Color.secondary
            let frames = kind == .free ? [CGRect(x: 2, y: 3, width: 25, height: 16), CGRect(x: 17, y: 10, width: 27, height: 17)]
                : kind.picture(in: CGRect(origin: .zero, size: size), gap: 2)
            for (index, frame) in frames.enumerated() {
                let shape = Path(roundedRect: frame, cornerRadius: 2)
                if kind == .free, index > 0 { context.blendMode = .copy }
                context.fill(shape, with: .color(color.opacity(kind == .free && index == 0 ? 0.3 : 0.6)))
            }
        }
    }
}

struct WindowLabel: View {
    @ObservedObject var model: LayoutEditorModel
    let window: WindowID
    var showsTitle = true

    var body: some View {
        HStack(spacing: 5) {
            AppIcon(model: model, window: window, side: 16)
            if showsTitle { Text(model.title(window)).font(.system(size: 11)).lineLimit(1).truncationMode(.tail) }
        }
    }
}

struct AppIcon: View {
    @ObservedObject var model: LayoutEditorModel
    let window: WindowID
    let side: CGFloat

    var body: some View {
        (model.icon(window).map(Image.init(nsImage:)) ?? Image(systemName: "macwindow")).resizable().scaledToFit().frame(width: side, height: side)
    }
}

struct WindowItem: View {
    @ObservedObject var model: LayoutEditorModel
    let window: WindowID
    let isFocused: Bool

    var body: some View {
        let pin = model.pinType(window)
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    WindowLabel(model: model, window: window)
                    if model.opensAfterRestart(window) { RestartMark() }
                }
                if let pin { Text(pin).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 21) }
            }
            Spacer(minLength: 0)
            PinButton(model: model, window: window)
        }
            .padding(.horizontal, 5).frame(height: pin == nil ? 22 : 36).frame(maxWidth: .infinity, alignment: .leading)
            .background(model.selected == window ? Color.accentColor.opacity(isFocused ? 0.45 : 0.25) : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
            .modifier(WindowControls(model: model, window: window))
    }
}

struct MiniWindow: View {
    static let barHeight: CGFloat = 20
    static let pinSpacing: CGFloat = 8
    @ObservedObject var model: LayoutEditorModel
    let window: WindowID
    let size: CGSize
    let isFocused: Bool
    var hasPin = true

    static func iconSide(_ size: CGSize) -> CGFloat { min(64, size.width * 0.5, (size.height - barHeight) * 0.5) }

    static func pinWidth(besideIconIn size: CGSize) -> CGFloat? {
        let side = iconSide(size)
        let width = min(34, max(20, (side * 0.55).rounded()))
        return side >= 14 && side + pinSpacing + width + 8 <= size.width ? width : nil
    }

    var body: some View {
        let isSelected = model.selected == window
        let tint = Color(nsColor: model.tint(window))
        let shape = RoundedRectangle(cornerRadius: 5)
        VStack(spacing: 0) {
            bar(isSelected: isSelected)
            if size.height > Self.barHeight { content.frame(maxWidth: .infinity, maxHeight: .infinity).background(tint.opacity(0.2)) }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(shape)
        .overlay { shape.strokeBorder(isSelected ? Color.accentColor.opacity(isFocused ? 1 : 0.6) : Color.primary.opacity(0.25), lineWidth: isSelected ? 2 : 1) }
    }

    private func bar(isSelected: Bool) -> some View {
        HStack(spacing: 6) {
            if size.width >= 110 {
                HStack(spacing: 3) { ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.8)).frame(width: 6, height: 6) } }
            }
            WindowLabel(model: model, window: window, showsTitle: size.width >= 50)
            Spacer(minLength: 0)
            if hasPin, size.width >= 50, Self.pinWidth(besideIconIn: size) == nil { PinButton(model: model, window: window) }
        }
        .padding(.horizontal, size.width >= 50 ? 7 : 3).frame(height: Self.barHeight)
        .background(isSelected ? Color.accentColor.opacity(isFocused ? 0.45 : 0.25) : Color.primary.opacity(0.1))
    }

    @ViewBuilder private var content: some View {
        let room = CGSize(width: size.width, height: size.height - Self.barHeight)
        let side = Self.iconSide(size)
        if side >= 14 {
            VStack(spacing: 4) {
                HStack(spacing: Self.pinSpacing) {
                    AppIcon(model: model, window: window, side: side)
                    if hasPin, let width = Self.pinWidth(besideIconIn: size) { PinButton(model: model, window: window, width: width) }
                }
                if room.height - side >= 30, room.width >= 50 { name(hasTwoLines: room.height - side >= 46) }
            }
        }
    }
}

private extension MiniWindow {
    @ViewBuilder func name(hasTwoLines: Bool) -> some View {
        let app = HStack(spacing: 4) {
            Text(model.appName(window)).font(.system(size: 12, weight: .medium))
            if model.opensAfterRestart(window) { RestartMark() }
        }
        let pin = hasPin ? model.pinType(window).map { Text($0).font(.system(size: 11)).foregroundStyle(.secondary) } : nil
        Group {
            if let pin, hasTwoLines {
                VStack(spacing: 1) {
                    app
                    pin
                }
            } else if let pin {
                HStack(spacing: 4) {
                    app.layoutPriority(1)
                    pin
                }
            } else {
                app
            }
        }.lineLimit(1).truncationMode(.tail).padding(.horizontal, 6)
    }
}

struct RestartMark: View {
    var body: some View {
        Image(systemName: "power").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).help("Opens after a restart").accessibilityLabel("Opens after a restart")
    }
}

struct PinButton: View {
    @ObservedObject var model: LayoutEditorModel
    let window: WindowID
    var width: CGFloat = 18

    var body: some View {
        if model.canPin(window) {
            let isPinned = model.pin(of: window) != nil
            Button { model.togglePin(window) } label: { PinPicture(isPinned: isPinned, width: width).contentShape(Rectangle()) }
                .buttonStyle(.plain).help(model.pinExplanation(window))
                .popover(isPresented: Binding(get: { model.pinning == window }, set: { if !$0, model.pinning == window { model.pinning = nil } }), arrowEdge: .bottom) {
                    PinChooser(model: model, window: window)
                }
        }
    }
}

struct PinPicture: View {
    let isPinned: Bool
    let width: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: width * 0.22)
        Image(systemName: isPinned ? "pin.fill" : "pin").font(.system(size: width * 0.5, weight: .semibold))
            .foregroundStyle(isPinned ? Color.white : Color.primary.opacity(0.75))
            .offset(y: isPinned ? 0.5 : 0)
            .frame(width: width, height: (width * 0.84).rounded())
            .background {
                if isPinned {
                    shape.fill(Color.accentColor.shadow(.inner(color: .black.opacity(0.55), radius: 1.5, y: 1)))
                } else {
                    shape.fill(Color(nsColor: .controlColor)).shadow(color: .black.opacity(0.35), radius: 0.8, y: 0.6)
                }
            }
            .overlay { shape.strokeBorder(Color.black.opacity(isPinned ? 0.3 : 0.12), lineWidth: 0.5) }
    }
}

struct PinChooser: View {
    private enum Kind { case launch, title }

    @ObservedObject var model: LayoutEditorModel
    let window: WindowID
    @State private var kind = Kind.launch
    @State private var number: Int
    @State private var title: String
    @State private var opensAfterRestart: Bool

    init(model: LayoutEditorModel, window: WindowID, byTitle: Bool = false) {
        self.model = model
        self.window = window
        _kind = State(initialValue: byTitle ? .title : .launch)
        _number = State(initialValue: model.launchNumber(of: window))
        _title = State(initialValue: model.fullTitle(window))
        _opensAfterRestart = State(initialValue: model.opensAfterRestart(window))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(heading).font(.headline).lineLimit(1)
            Picker("Which windows open here", selection: $kind) {
                Text("By launch order").tag(Kind.launch)
                Text("By title").tag(Kind.title)
            }.pickerStyle(.segmented).labelsHidden()
            if kind == .launch {
                Picker("Window", selection: $number) {
                    ForEach(model.launchChoices(for: window), id: \.number) { Text($0.title).tag($0.number) }
                }.labelsHidden()
                Text("Counted in the order \(model.appName(window)) opens its windows.").font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                TextField("Text in the title", text: $title).textFieldStyle(.roundedBorder).onSubmit(pin)
                Text("Windows whose title contains this text. It has to fit this window too.").font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Open \(model.appName(window).shortened(to: 20)) after a restart", isOn: $opensAfterRestart)
                .help("When your Mac restarts, Tabtop asks once and then opens it in this tab")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.pinning = nil }.keyboardShortcut(.cancelAction)
                Button("Pin", action: pin).keyboardShortcut(.defaultAction).disabled(kind == .title && !model.canPin(window, title: title))
            }
        }.padding(14).frame(width: 280)
    }

    private var heading: String {
        let place = model.area(of: window).map { ": \(model.preview.kind.areaTitle($0))" } ?? " to this tab"
        return "Pin \(model.appName(window).shortened(to: 20))\(place)"
    }

    private func pin() {
        if kind == .title {
            model.pin(window, title: title, opensAfterRestart: opensAfterRestart)
        } else {
            model.pin(window, number: number, opensAfterRestart: opensAfterRestart)
        }
    }
}

struct WindowControls: ViewModifier {
    @ObservedObject var model: LayoutEditorModel
    let window: WindowID

    func body(content: Content) -> some View {
        let canMove = model.canMove(window)
        let isAway = model.preview.away.contains(window)
        content
            .opacity(isAway ? 0.45 : model.drag?.window == window ? 0.35 : 1)
            .contentShape(Rectangle())
            .onTapGesture { model.select(window) }
            .dragsWindow(window, in: model, isOn: canMove)
            .help(isAway ? "\(model.label(window)). Minimized, hidden or full screen, so it takes no area now." : model.label(window))
            .contextMenu { menu }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.label(window)).accessibilityValue(model.place(of: window) + (model.pinType(window).map { " Pinned: \($0)." } ?? "") + (model.opensAfterRestart(window) ? " Opens after a restart." : ""))
            .accessibilityAddTraits(model.selected == window ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.select(window) }
            .accessibilityActions {
                if model.canPin(window) { Button(model.pin(of: window) == nil ? "Pin" : "Unpin") { model.togglePin(window) } }
                if canMove { actions }
            }
    }

    @ViewBuilder private var actions: some View {
        ForEach(Side.allCases, id: \.self) { side in
            if let tile = model.preview.tile(of: window), let next = model.preview.neighbor(of: tile, on: side) {
                Button("Swap \(side.word)") { model.put(window, .place(.swap(with: next.front))) }
                Button("Stack \(side.word)") { model.put(window, .place(.stack(on: next.slot))) }
            }
        }
        Button(model.isFloating(window) ? "Tile" : "Float") { model.toggleFloating(window) }
    }

    @ViewBuilder private var menu: some View {
        Button(model.isFloating(window) ? "Put in the Layout" : "Float") { model.toggleFloating(window) }.disabled(!model.canMove(window))
        Toggle("Fill Screen", isOn: Binding(get: { model.fillsScreen(window) }, set: { _ in model.toggleFillScreen(window) })).disabled(!model.canFillScreen(window))
        Divider()
        Toggle("Always Open This Window Here", isOn: Binding(get: { model.alwaysOpensHere(window) }, set: { _ in model.toggleAlwaysOpensHere(window) }))
        Toggle("Always Open This Window in This Area", isOn: Binding(get: { model.alwaysOpensInThisArea(window) }, set: { _ in model.toggleAlwaysOpensInThisArea(window) }))
            .disabled(model.area(of: window) == nil)
        Toggle("Always Open All \(model.appName(window)) Windows Here", isOn: Binding(get: { model.opensAllHere(window) }, set: { _ in model.toggleAppOpensHere(window) }))
        if let rule = model.rule(for: window) {
            MoveRuleMenu(model: model, rule: rule)
            SwitchToggle(model: model, rule: rule)
        }
        Toggle("Open \(model.appName(window)) After a Restart", isOn: Binding(get: { model.opensAfterRestart(window) }, set: { model.setOpensAfterRestart(window, $0) }))
        Divider()
        Toggle("Always Float This Window", isOn: Binding(get: { model.alwaysFloats(window) }, set: { _ in model.toggleAlwaysFloat(window) }))
        Toggle("Always Float All \(model.appName(window)) Windows", isOn: Binding(get: { model.alwaysFloatsAll(window) }, set: { _ in model.toggleAlwaysFloatAll(window) }))
    }
}

struct LayoutBoard: View {
    static let space = "board"
    static let shelfWidth: CGFloat = 146
    @ObservedObject var model: LayoutEditorModel
    @FocusState.Binding var isFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: LayoutEditorModel.shelfGap) {
            screen
            shelf
        }
        .coordinateSpace(.named(Self.space))
        .overlay(alignment: .topLeading) { lifted }
        .focusable().focused($isFocused).focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat], action: press)
        .accessibilityElement(children: .contain).accessibilityLabel("Windows")
    }

    private func press(_ press: KeyPress) -> KeyPress.Result {
        if let side = Side(press.key) {
            if press.modifiers.contains(.option) { model.move(side, stacks: true) } else if press.modifiers.contains(.shift) { model.move(side) } else { model.pick(side) }
            return .handled
        }
        if press.characters.lowercased() == "f", let window = model.selected {
            model.toggleFloating(window)
            return .handled
        }
        if press.characters.lowercased() == "p", let window = model.selected {
            model.togglePin(window)
            return .handled
        }
        return .ignored
    }

    private var screen: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))
            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.18))
            ForEach(model.preview.emptyAreas) { empty in
                let frame = model.onCanvas(empty.frame)
                EmptyAreaCard(model: model, empty: empty, size: frame.size).offset(x: frame.minX, y: frame.minY)
            }
            ForEach(model.preview.tiles) { tile in
                let frame = model.onCanvas(tile.frame)
                TileCard(model: model, tile: tile, size: frame.size, isFocused: isFocused).offset(x: frame.minX, y: frame.minY)
            }
            ForEach(model.looseFrames, id: \.window) { item in
                MiniWindow(model: model, window: item.window, size: item.frame.size, isFocused: isFocused).modifier(WindowControls(model: model, window: item.window))
                    .offset(x: item.frame.minX, y: item.frame.minY)
            }
            ForEach(model.preview.borders, content: border)
            if let highlight = model.highlight {
                RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.3))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 2) }
                    .overlay(alignment: .bottom) { Text(highlight.word).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 7).padding(.vertical, 2).background(.regularMaterial, in: Capsule()).padding(6) }
                    .frame(width: highlight.frame.width, height: highlight.frame.height).offset(x: highlight.frame.minX, y: highlight.frame.minY)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: model.canvas.width, height: model.canvas.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func border(_ border: LayoutPreview.Border) -> some View {
        let line = model.onCanvas(border.line)
        let sideways = border.movesSideways
        let isMoving = model.movingBorder == border.id
        return ZStack {
            Color.clear
            Capsule().fill(isMoving ? Color.accentColor : Color.secondary.opacity(0.7)).frame(width: sideways ? 4 : 28, height: sideways ? 28 : 4)
            if isMoving {
                Text(model.share(before: border)).font(.system(size: 11, weight: .semibold).monospacedDigit()).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.regularMaterial, in: Capsule()).fixedSize().offset(x: sideways ? 0 : 34, y: sideways ? 28 : 0)
            }
        }
        .frame(width: sideways ? 12 : line.width, height: sideways ? line.height : 12)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active = phase { (sideways ? NSCursor.resizeLeftRight : .resizeUpDown).set() } else { NSCursor.arrow.set() }
        }
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
            .onChanged { model.moveBorder(border, to: $0.location) }
            .onEnded { _ in model.endBorder() })
        .offset(x: sideways ? line.midX - 6 : line.minX, y: sideways ? line.minY : line.midY - 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sideways ? "Border after column \(border.column + 1)" : "Border under row \(border.row! + 1) of column \(border.column + 1)")
        .accessibilityValue(model.share(before: border))
        .accessibilityAdjustableAction { model.nudge(border, by: $0 == .increment ? 0.05 : -0.05) }
    }

    private var shelf: some View {
        let isTarget = model.drag?.target == .shelf
        return ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    heading("Floating")
                    Spacer(minLength: 0)
                    AddApp(model: model, spot: .floating, title: "Add").controlSize(.small)
                }
                if model.preview.isTiled {
                    if model.preview.floating.isEmpty && model.floatingRules.isEmpty { hint("Drag a window here to float it") }
                    ForEach(model.preview.floating, id: \.self) { WindowItem(model: model, window: $0, isFocused: isFocused) }
                    ForEach(model.floatingRules) { WaitingItem(model: model, rule: $0) }
                } else {
                    hint("Pick another layout to arrange these windows.")
                }
                if !model.preview.away.isEmpty {
                    heading("Not on screen").padding(.top, 6)
                    ForEach(model.preview.away, id: \.self) { WindowItem(model: model, window: $0, isFocused: isFocused) }
                }
                if !model.otherRules.isEmpty {
                    heading("Also open here").padding(.top, 6)
                    ForEach(model.otherRules) { WaitingItem(model: model, rule: $0) }
                }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: Self.shelfWidth, maxWidth: 260).frame(minHeight: model.canvas.height, maxHeight: max(model.canvas.height, 150))
        .background(isTarget ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isTarget ? Color.accentColor : Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: isTarget ? 2 : 1, dash: [4, 3])) }
    }

    private func heading(_ text: String) -> some View { Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
    private func hint(_ text: String) -> some View { Text(text).font(.system(size: 11)).foregroundStyle(.secondary) }

    @ViewBuilder private var lifted: some View {
        if let drag = model.drag {
            Group {
                if let window = drag.window {
                    MiniWindow(model: model, window: window, size: CGSize(width: 124, height: 76), isFocused: isFocused, hasPin: false)
                } else if let rule = drag.rule.flatMap(model.rule) {
                    LiftedRule(model: model, rule: rule)
                }
            }
            .shadow(radius: 5, y: 2).position(x: drag.point.x, y: drag.point.y).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct SwitchToggle: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule

    var body: some View {
        Toggle("Switch Here When \(rule.app) Opens", isOn: Binding(get: { rule.switches && model.switchesToOpenedApps }, set: { model.act(.switchToApp(rule.rule.bundleID, $0)) }))
            .disabled(!model.switchesToOpenedApps)
    }
}

struct MoveRuleMenu: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule

    var body: some View {
        let tabs = model.otherTabs
        Menu(rule.takesArea ? "Always Open in Another Tab" : "Always Open All \(rule.app) Windows in Another Tab") {
            ForEach(tabs, id: \.id) { tab in Button(tab.name) { model.move(rule.rule, to: tab.id) } }
        }.disabled(tabs.isEmpty)
    }
}

struct RuleMenu: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule

    var body: some View {
        if rule.takesArea, model.preview.isTiled {
            Picker("Area", selection: Binding(get: { model.preview.kind.shownArea(rule.area) }, set: { model.chooseArea($0, for: rule) })) {
                Text("Any").tag(Int?.none)
                ForEach(model.preview.kind.areaChoices(keeping: rule.area), id: \.area) { Text($0.title).tag(Int?.some($0.area)) }
            }.disabled(rule.floats)
            Divider()
        }
        SwitchToggle(model: model, rule: rule)
        Toggle("Open \(rule.app) After a Restart", isOn: Binding(get: { rule.opensAfterRestart }, set: { model.act(.openAfterRestart(rule.rule.bundleID, $0)) }))
        Toggle("Always Float", isOn: Binding(get: { rule.floats }, set: { _ in model.toggleFloats(rule) }))
        MoveRuleMenu(model: model, rule: rule)
        Divider()
        Button("Remove") { model.act(.removeRule(rule.rule)) }
    }
}

struct RuleIcon: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule
    let side: CGFloat

    var body: some View {
        (model.look(rule.rule.bundleID).icon.map(Image.init(nsImage:)) ?? Image(systemName: "macwindow")).resizable().scaledToFit().frame(width: side, height: side)
    }
}

struct LiftedRule: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        VStack(spacing: 4) {
            RuleIcon(model: model, rule: rule, side: 32).opacity(0.6)
            Text(rule.app).font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 6)
        }
        .frame(width: 124, height: 76)
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay { shape.strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
    }
}

struct RemoveRuleButton: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule
    var width: CGFloat = 18

    var body: some View {
        Button { model.act(.removeRule(rule.rule)) } label: { PinPicture(isPinned: true, width: width).contentShape(Rectangle()) }
            .buttonStyle(.plain).help("Opens here. Click to remove.").accessibilityLabel("Remove \(rule.label)")
    }
}

struct WaitingItem: View {
    @ObservedObject var model: LayoutEditorModel
    let rule: LayoutEditorModel.Rule

    var body: some View {
        HStack(spacing: 4) {
            RuleIcon(model: model, rule: rule, side: 16).opacity(0.6)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(rule.app).font(.system(size: 11))
                    if rule.opensAfterRestart { RestartMark() }
                }
                Text(rule.kind).font(.system(size: 10)).foregroundStyle(.secondary)
            }.lineLimit(1)
            Spacer(minLength: 0)
            RemoveRuleButton(model: model, rule: rule)
        }
        .padding(.horizontal, 5).frame(height: 36).frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)) }
        .contentShape(Rectangle()).dragsRule(rule, in: model).help(rule.label).contextMenu { RuleMenu(model: model, rule: rule) }
    }
}

struct EmptyAreaCard: View {
    @ObservedObject var model: LayoutEditorModel
    let empty: LayoutPreview.EmptyArea
    let size: CGSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        content
            .frame(width: size.width, height: size.height)
            .background(Color.primary.opacity(0.03), in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            .accessibilityElement(children: .contain).accessibilityLabel("\(model.preview.kind == .even ? "Tab" : model.preview.kind.areaTitle(empty.area)), empty")
    }

    @ViewBuilder private var content: some View {
        if let rule = empty.waiting.flatMap(model.rule) {
            let side = min(48, size.width * 0.4, size.height * 0.35)
            VStack(spacing: 4) {
                HStack(spacing: MiniWindow.pinSpacing) {
                    RuleIcon(model: model, rule: rule, side: side).opacity(0.5)
                    RemoveRuleButton(model: model, rule: rule, width: min(30, max(18, side * 0.55)))
                }
                if size.height >= 70 {
                    HStack(spacing: 4) {
                        Text(rule.app).font(.system(size: 12, weight: .medium))
                        if rule.opensAfterRestart { RestartMark() }
                    }
                    Text(model.pinKind(rule.rule)).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if size.height >= 110 { Text("Not open yet").font(.system(size: 10)).foregroundStyle(.secondary) }
            }
            .lineLimit(1).padding(.horizontal, 6).frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle()).dragsRule(rule, in: model).help(rule.label).contextMenu { RuleMenu(model: model, rule: rule) }
        } else {
            AddApp(model: model, spot: .area(empty.area), title: "Add")
        }
    }
}

struct AddApp: View {
    @ObservedObject var model: LayoutEditorModel
    let spot: LayoutEditorModel.Spot
    let title: String
    @State private var asksForTitle = false

    var body: some View {
        Menu {
            ForEach(model.apps, id: \.bundleID) { app in Button(app.name) { model.add(app.bundleID, to: spot) } }
            Divider()
            if spot == .floating {
                Menu("All Windows of") { ForEach(model.apps + model.otherApps, id: \.bundleID) { app in Button(app.name) { model.addAllWindows(of: app.bundleID) } } }
            }
            if !model.otherApps.isEmpty {
                Menu("Other Apps") { ForEach(model.otherApps, id: \.bundleID) { app in Button(app.name) { model.add(app.bundleID, to: spot) } } }
            }
            Button("Windows With a Title…") { asksForTitle = true }
        } label: { Label(title, systemImage: "plus") }
        .labelStyle(.titleAndIcon).menuIndicator(.hidden).fixedSize()
        .help("Choose an app whose window opens here").accessibilityLabel(spokenTitle)
        .popover(isPresented: $asksForTitle, arrowEdge: .bottom) { TitleForm(model: model, spot: spot) { asksForTitle = false } }
    }

    private var spokenTitle: String {
        switch spot {
        case .area(let area): return model.preview.kind == .even ? "Add an app" : "Add an app to \(model.preview.kind.areaTitle(area))"
        case .column: return "Add a column"
        case .floating: return "Add an app to Floating"
        }
    }
}

struct TitleForm: View {
    @ObservedObject var model: LayoutEditorModel
    let spot: LayoutEditorModel.Spot
    let close: () -> Void
    @State private var app: String?
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Windows with a title").font(.headline)
            Picker("App", selection: $app) {
                Text("Choose an app").tag(String?.none)
                ForEach(model.apps + model.otherApps, id: \.bundleID) { Text($0.name.shortened(to: 40)).tag(String?.some($0.bundleID)) }
            }.labelsHidden()
            TextField("Text in the title", text: $title).textFieldStyle(.roundedBorder).onSubmit(add)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button("Add", action: add).keyboardShortcut(.defaultAction).disabled(!isComplete)
            }
        }.padding(14).frame(width: 280)
    }

    private var isComplete: Bool { app != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func add() {
        guard let app, isComplete else { return }
        model.add(app, title: title, to: spot)
        close()
    }
}

struct TileCard: View {
    private static let peek: CGFloat = 18
    private static let smallestFront: CGFloat = 60
    @ObservedObject var model: LayoutEditorModel
    let tile: LayoutPreview.Tile
    let size: CGSize
    let isFocused: Bool

    var body: some View {
        let behind = Array(model.backToFront(tile).dropLast())
        let showsBars = CGFloat(behind.count) * Self.peek + Self.smallestFront <= size.height
        let top = behind.isEmpty ? 0 : showsBars ? CGFloat(behind.count) * Self.peek : 24
        ZStack(alignment: .top) {
            if showsBars {
                ForEach(Array(behind.enumerated()), id: \.element) { index, window in
                    let inset = CGFloat(min(behind.count - index, 3)) * 3
                    mini(window, CGSize(width: size.width - inset * 2, height: Self.peek + 6)).offset(y: CGFloat(index) * Self.peek)
                }
            } else {
                icons(behind).frame(height: top)
            }
            mini(tile.front, CGSize(width: size.width, height: size.height - top)).offset(y: top)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .accessibilityElement(children: .contain).accessibilityLabel("Area \(tile.area)")
    }

    private func mini(_ window: WindowID, _ size: CGSize) -> some View {
        MiniWindow(model: model, window: window, size: CGSize(width: max(size.width, 0), height: max(size.height, 0)), isFocused: isFocused)
            .modifier(WindowControls(model: model, window: window))
    }

    private func icons(_ windows: [WindowID]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(windows, id: \.self) { window in
                    AppIcon(model: model, window: window, side: 16).padding(3)
                        .background(model.selected == window ? Color.accentColor.opacity(isFocused ? 0.45 : 0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .modifier(WindowControls(model: model, window: window))
                }
            }
        }
    }
}

struct LayoutEditorView: View {
    static let width: CGFloat = 660
    @ObservedObject var model: LayoutEditorModel
    @FocusState private var isBoardFocused: Bool
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    identity
                    LayoutChoices(model: model)
                    VStack(alignment: .leading, spacing: 6) {
                        LayoutBoard(model: model, isFocused: $isBoardFocused)
                        HStack(spacing: 12) {
                            Text(model.summary).font(.callout.monospacedDigit()).lineLimit(1)
                            if model.preview.canAddColumn {
                                AddApp(model: model, spot: .column, title: "Add Column").controlSize(.small)
                            }
                        }.foregroundStyle(.secondary).frame(minHeight: 20)
                    }
                    options
                    if model.displays.count > 1 { displayPicker }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack {
                Text("Arrows pick, ⇧ moves, ⌥ stacks, F floats, P pins, ⌘Z undoes.").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    .background { Button("", action: model.cancel).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
                Spacer(minLength: 8)
                Text("Changes save as you make them.").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }.padding(12)
        }
        .onAppear { isBoardFocused = true }
    }

    private var identity: some View {
        HStack(spacing: 8) {
            Menu { iconMenu } label: {
                Label { Text("Icon") } icon: { model.tabNow.icon.flatMap(ItemLook.image).map(Image.init(nsImage:)) ?? Image(systemName: "photo") }
            }.fixedSize().help("The tab's icon").accessibilityLabel("Icon")
            TextField(model.automaticName.isEmpty ? "Named after its apps" : model.automaticName, text: Binding(get: { model.typedName ?? model.name }, set: model.typeName))
                .focused($isNameFocused).onChange(of: isNameFocused) { if !isNameFocused { model.saveName() } }
                .onSubmit {
                    model.saveName()
                    isBoardFocused = true
                }
                .textFieldStyle(.roundedBorder).help("Leave it empty to name the tab after its apps").accessibilityLabel("Tab name")
        }.labelStyle(.titleAndIcon)
    }

    @ViewBuilder private var iconMenu: some View {
        choice("Automatic", nil, isOn: model.tabNow.icon == nil) { model.setIcon(nil) }
        Divider()
        ForEach(IconCatalog.common, id: \.symbol) { icon in
            choice(icon.name, ItemLook.image(for: icon.symbol), isOn: model.tabNow.icon == icon.symbol) { model.setIcon(icon.symbol) }
        }
        Divider()
        Button("More Icons…", action: model.chooseIcon)
    }

    private func choice(_ title: String, _ image: NSImage?, isOn: Bool, _ pick: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in pick() })) {
            if let image { Label { Text(title) } icon: { Image(nsImage: image) } } else { Text(title) }
        }
    }

    private var options: some View {
        HStack(spacing: 18) {
            Picker("Gaps", selection: Binding(get: { model.gap }, set: { model.gap = $0 })) {
                ForEach(model.gapChoices, id: \.self) { Text($0 == 0 ? "None" : "\(Int($0))").tag($0).accessibilityLabel(LayoutKind.gapName($0)) }
            }.pickerStyle(.segmented).fixedSize()
            Picker("New windows", selection: Binding(get: { model.tilesNewWindows }, set: { model.tilesNewWindows = $0 })) {
                Text("Tile").tag(true)
                Text("Float").tag(false)
            }.pickerStyle(.segmented).fixedSize()
        }.disabled(!model.preview.isTiled)
    }

    private var displayPicker: some View {
        Picker("Display", selection: Binding(get: { model.display }, set: { model.display = $0 })) {
            ForEach(model.displays, id: \.self) { Text(model.displayName($0).shortened(to: 30)).tag($0) }
        }.fixedSize().help("The display this tab is on")
    }
}
