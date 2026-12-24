// SPDX-License-Identifier: MIT

import CoreGraphics

public enum Fit {
    static let shortestWindow: CGFloat = 120

    public static func display(for frame: CGRect, _ displays: [DisplayArea]) -> DisplayArea? {
        guard let bounds = Parking.homeDisplay(for: frame, displays: displays.map(\.bounds)) else { return nil }
        return displays.first { $0.bounds == bounds }
    }

    public static func belowStrip(_ frame: CGRect, _ displays: [DisplayArea]) -> CGRect {
        guard let area = display(for: frame, displays), frame.intersects(area.bounds),
              frame.minY < area.usable.minY else { return frame }
        let overlap = area.usable.minY - frame.minY
        return CGRect(x: frame.minX, y: area.usable.minY, width: frame.width,
                      height: max(frame.height - overlap, min(frame.height, shortestWindow)))
    }

    public static func clearOfStrip(_ frame: CGRect, _ displays: [DisplayArea]) -> CGRect {
        guard let area = display(for: frame, displays), frame.intersects(area.bounds),
              frame.minY < area.usable.minY else { return frame }
        return CGRect(x: frame.minX, y: area.usable.minY, width: frame.width, height: min(frame.height, area.usable.height))
    }

    public static func into(_ frame: CGRect, from old: CGRect?, to new: CGRect) -> CGRect {
        func side(_ start: CGFloat, _ length: CGFloat, _ oldStart: CGFloat?, _ oldLength: CGFloat?,
                  _ newStart: CGFloat, _ newLength: CGFloat) -> (CGFloat, CGFloat) {
            let size = min(length, newLength)
            guard let oldStart, let oldLength else {
                return (newStart + ((newLength - size) / 2).rounded(), size)
            }
            if length >= oldLength * 0.97 { return (newStart, newLength) }
            let slack = oldLength - length
            let share = min(max((start - oldStart) / slack, 0), 1)
            return (newStart + (share * (newLength - size)).rounded(), size)
        }
        let (x, width) = side(frame.minX, frame.width, old?.minX, old?.width, new.minX, new.width)
        let (y, height) = side(frame.minY, frame.height, old?.minY, old?.height, new.minY, new.height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    public static func isReachable(_ frame: CGRect, _ displays: [DisplayArea]) -> Bool {
        guard let home = display(for: frame, displays) else { return false }
        let titleBar = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 30)
        let visible = displays.map { $0.bounds.intersection(titleBar) }.filter { !$0.isNull }
        return visible.contains { $0.width >= min(100, frame.width / 2) && $0.height >= 10 }
            && frame.width <= home.bounds.width + 2 && frame.height <= home.bounds.height + 2
    }

    public static func recovered(_ frame: CGRect, _ displays: [DisplayArea]) -> CGRect {
        guard !isReachable(frame, displays), let area = display(for: frame, displays) else { return frame }
        return into(frame, from: nil, to: area.usable)
    }

    public static func close(_ a: CGSize, _ b: CGSize) -> Bool { abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2 }

    public static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 2 && abs(a.minY - b.minY) <= 2
            && abs(a.width - b.width) <= 2 && abs(a.height - b.height) <= 2
    }
}
