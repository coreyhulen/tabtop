// SPDX-License-Identifier: MIT

import CoreGraphics

public struct DisplayArea: Equatable {
    public let id: DisplayID
    public let bounds: CGRect
    public let usable: CGRect

    public init(id: DisplayID = "", bounds: CGRect, usable: CGRect) {
        self.id = id
        self.bounds = bounds
        self.usable = usable
    }

    public func reservingStrip(_ height: CGFloat = StripLayout.compactHeight) -> DisplayArea {
        return DisplayArea(id: id, bounds: bounds,
                           usable: CGRect(x: usable.minX, y: usable.minY + height,
                                          width: usable.width, height: usable.height - height))
    }

    public func usableWithoutStrip(_ height: CGFloat) -> CGRect {
        let top = max(usable.minY - height, bounds.minY)
        return CGRect(x: usable.minX, y: top, width: usable.width, height: usable.maxY - top)
    }

    public static func keepingKnownBars(_ new: [DisplayArea], from old: [DisplayArea]) -> [DisplayArea] {
        new.map { area in
            old.first { $0.id == area.id && $0.bounds == area.bounds && area.usable.contains($0.usable) } ?? area
        }
    }

    public static func topLeftOrigin(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}

public enum ParkTarget: String, CaseIterable {
    case current = "Current parking spot"
    case usableBottomRight = "Usable area, bottom right"
    case displayBottomLeft = "Full display, bottom left"

    public func origin(for window: CGRect, displays: [DisplayArea]) -> CGPoint {
        let bounds = displays.map(\.bounds)
        guard let home = Parking.homeDisplay(for: window, displays: bounds),
              let display = displays.first(where: { $0.bounds == home })
        else { return window.origin }
        switch self {
        case .current:
            return Parking.origin(for: window, displays: bounds)
        case .usableBottomRight:
            return CGPoint(x: display.usable.maxX - 1, y: display.usable.maxY - 1)
        case .displayBottomLeft:
            return CGPoint(x: display.bounds.minX + 1 - window.width, y: display.bounds.maxY - 1)
        }
    }
}

public enum ParkComparison {
    public struct Total: Equatable {
        public let target: ParkTarget
        public let visibleArea: CGFloat
    }

    public static func windowsAnsweredEverywhere(_ areas: [ParkTarget: [UInt32: CGFloat]]) -> Set<UInt32> {
        let sets = ParkTarget.allCases.map { Set((areas[$0] ?? [:]).keys) }
        return sets.dropFirst().reduce(sets[0]) { $0.intersection($1) }
    }

    public static func totals(_ areas: [ParkTarget: [UInt32: CGFloat]]) -> [Total] {
        let shared = windowsAnsweredEverywhere(areas)
        guard !shared.isEmpty else { return [] }
        return ParkTarget.allCases.map { target in
            Total(target: target, visibleArea: shared.reduce(0) { $0 + (areas[target]?[$1] ?? 0) })
        }
    }

    public static func best(_ totals: [Total]) -> [ParkTarget] {
        guard let least = totals.map(\.visibleArea).min() else { return [] }
        return totals.filter { $0.visibleArea == least }.map(\.target)
    }
}
