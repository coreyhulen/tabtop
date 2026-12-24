import CoreGraphics

public struct StripLayout: Equatable {
    public static let compactHeight: CGFloat = 26
    public static let tallHeight: CGFloat = 32
    static let leading: CGFloat = 38
    static let plusSize: CGFloat = 20
    static let trailing: CGFloat = 50
    static let otherWidth: CGFloat = 84
    public static let otherGap: CGFloat = 12
    static let iconArea: CGFloat = 34
    static let widest: CGFloat = 220

    public enum Hit: Equatable { case tab(Int), close(Int), plus, other, desktop, settings, empty }

    public let width: CGFloat
    public let height: CGFloat
    public let count: Int
    public let tabWidth: CGFloat
    public let hasOther: Bool

    public init(width: CGFloat, count: Int, hasOther: Bool = false, height: CGFloat = compactHeight) {
        self.hasOther = hasOther
        self.height = height
        self.width = width
        self.count = count
        let room = width - Self.leading - Self.plusSize - Self.trailing
            - (hasOther ? Self.otherWidth + Self.otherGap : 0)
        tabWidth = max(min(Self.widest, (room / CGFloat(max(count, 1))).rounded(.down)), 1)
    }

    public func tab(_ index: Int) -> CGRect {
        CGRect(x: Self.leading + CGFloat(index) * tabWidth, y: 2, width: tabWidth, height: height - 2)
    }

    public var plus: CGRect {
        CGRect(x: tab(count).minX + 6, y: (height - Self.plusSize) / 2 + 1, width: Self.plusSize, height: Self.plusSize)
    }

    public var other: CGRect? {
        guard hasOther else { return nil }
        return CGRect(x: width - Self.iconArea - Self.otherWidth, y: 2, width: Self.otherWidth, height: height - 2)
    }

    public var desktop: CGRect { icon(at: 7) }
    public var settings: CGRect { icon(at: width - 7 - Self.plusSize) }
    public var desktopArea: CGRect { CGRect(x: 0, y: 0, width: Self.iconArea, height: height) }
    public var settingsArea: CGRect { CGRect(x: width - Self.iconArea, y: 0, width: Self.iconArea, height: height) }

    private func icon(at x: CGFloat) -> CGRect {
        CGRect(x: x, y: (height - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public func showsClose(isActive: Bool, isHovered: Bool) -> Bool {
        tabWidth >= 100 || tabWidth >= 64 && isHovered || tabWidth >= 80 && isActive
    }

    public var showsName: Bool { tabWidth >= 64 }
    public var iconInset: CGFloat { tabWidth >= 100 ? 10 : 7 }
    public var closeInset: CGFloat { tabWidth >= 100 ? 23 : 19 }

    public func closeButton(_ index: Int) -> CGRect {
        let frame = tab(index)
        return CGRect(x: frame.maxX - closeInset, y: frame.midY - 8, width: 16, height: 16)
    }

    private func fullHeight(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 0, width: rect.width, height: height)
    }

    public func hit(_ point: CGPoint, activeIndex: Int?) -> Hit {
        if point.x < desktopArea.maxX { return .desktop }
        if point.x >= settingsArea.minX { return .settings }
        if let other, fullHeight(other).contains(point) { return .other }
        if fullHeight(plus.insetBy(dx: -5, dy: 0)).contains(point) { return .plus }
        let index = Int(((point.x - Self.leading) / tabWidth).rounded(.down))
        guard point.x >= Self.leading, index < count else { return .empty }
        if showsClose(isActive: index == activeIndex, isHovered: true),
           fullHeight(closeButton(index).insetBy(dx: -2, dy: 0)).contains(point) { return .close(index) }
        return .tab(index)
    }

    public func dropIndex(draggedMidX: CGFloat) -> Int {
        min(max(Int(((draggedMidX - Self.leading) / tabWidth).rounded(.down)), 0), max(count - 1, 0))
    }
}
