// SPDX-License-Identifier: MIT

@testable import TileCore

extension Desk {
    mutating func toggleDesktop(on display: DisplayID) { workspaces.setDesktop(!workspaces.desktops.contains(display), on: display) }

    mutating func toggleMaximized() {
        if let id = focusedWindow { _ = setMaximized(id, !isMaximized(id)) }
    }

    mutating func toggleFilling() {
        if let id = focusedWindow { _ = setFilling(id, !isFilling(id)) }
    }

    mutating func toggleFloating() {
        if let id = focusedWindow, canFloat(id) { setFloating(id, !isFloating(id)) }
    }
}

extension Workspaces {
    mutating func reorder(_ id: TabID, to index: Int) { place(id, at: TabSpot(index: index, group: tab(id)?.group)) }
}
