// SPDX-License-Identifier: MIT

import CoreGraphics

public enum StripCover: Equatable { case fullScreen, filled }

public struct StripReveal {
    static let menuBarHeight: CGFloat = 24
    static let slack: CGFloat = 8

    private var covers: [DisplayID: StripCover] = [:]
    private var revealed: Set<DisplayID> = []

    public init() {}

    public func isShown(on display: DisplayID) -> Bool { covers[display] == nil || revealed.contains(display) }

    public func frame(on area: DisplayArea, height: CGFloat, isDragging: Bool) -> CGRect {
        let usual = area.usable.minY - height
        let belowMenuBar = max(usual, area.bounds.minY + Self.menuBarHeight)
        let top: CGFloat
        switch covers[area.id] {
        case .fullScreen: top = belowMenuBar + Desk.titleBarHeight
        case .filled where !isDragging: top = belowMenuBar
        default: top = usual
        }
        return CGRect(x: area.bounds.minX, y: top, width: area.bounds.width, height: height)
    }

    public mutating func update(covers new: [DisplayID: StripCover], displays: [DisplayArea], height: CGFloat, pointer: CGPoint, inUse: Set<DisplayID>) {
        let old = covers
        covers = new
        revealed.formIntersection(new.keys)
        for area in displays {
            guard let cover = new[area.id] else { continue }
            let strip = frame(on: area, height: height, isDragging: false)
            let isAcross = pointer.x >= area.bounds.minX && pointer.x <= area.bounds.maxX
            let isAtTopEdge = isAcross && abs(pointer.y - area.bounds.minY) <= 1
            let isNear = isAcross && pointer.y >= area.bounds.minY - 1 && pointer.y <= strip.maxY + Self.slack
            let wasJustClicked = cover == .filled && old[area.id] == nil && strip.contains(pointer)
            if inUse.contains(area.id) || isAtTopEdge || wasJustClicked {
                revealed.insert(area.id)
            } else if !isNear {
                revealed.remove(area.id)
            }
        }
    }
}
