// SPDX-License-Identifier: MIT

import CoreGraphics

public enum Parking {
    public static let tallestSliver: CGFloat = 60

    public static func origin(for window: CGRect, displays: [CGRect]) -> CGPoint {
        guard let home = homeDisplay(for: window, displays: displays) else { return window.origin }
        let ordered = [home] + displays.filter { $0 != home }
        let candidates = ordered.flatMap { corners(of: $0, width: window.width) }
        return candidates.enumerated().min { a, b in
            let areaA = expectedVisibleArea(at: a.element, size: window.size, displays)
            let areaB = expectedVisibleArea(at: b.element, size: window.size, displays)
            return areaA == areaB ? a.offset < b.offset : areaA < areaB
        }!.element
    }

    public static func isParked(_ frame: CGRect, displays: [CGRect]) -> Bool {
        displays.contains { display in
            frame.minY >= display.maxY - tallestSliver * 2 && frame.minY <= display.maxY + 2
                && corners(of: display, width: frame.width).contains { abs($0.x - frame.minX) <= 2 }
        }
    }

    private static func corners(of display: CGRect, width: CGFloat) -> [CGPoint] {
        [CGPoint(x: display.maxX - 1, y: display.maxY - 1),
         CGPoint(x: display.minX + 1 - width, y: display.maxY - 1)]
    }

    private static func expectedVisibleArea(at corner: CGPoint, size: CGSize, _ displays: [CGRect]) -> CGFloat {
        let landed = CGRect(x: corner.x, y: corner.y + 1 - tallestSliver, width: size.width, height: size.height)
        return visibleArea(landed, displays)
    }

    public static func homeDisplay(for window: CGRect, displays: [CGRect]) -> CGRect? {
        let best = displays.max { area($0.intersection(window)) < area($1.intersection(window)) }
        guard let best, area(best.intersection(window)) > 0 else { return displays.first }
        return best
    }

    public static func visibleArea(_ rect: CGRect, _ displays: [CGRect]) -> CGFloat {
        displays.reduce(0) { $0 + area($1.intersection(rect)) }
    }

    public static func visibleSize(_ rect: CGRect, _ displays: [CGRect]) -> CGSize {
        let shown = displays.map { $0.intersection(rect) }.max { area($0) < area($1) }
        guard let shown, area(shown) > 0 else { return .zero }
        return shown.size
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
}
