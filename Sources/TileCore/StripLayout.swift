import CoreGraphics

public struct StripLayout: Equatable {
    public static let height: CGFloat = 26
    static let leading: CGFloat = 10
    static let plusSize: CGFloat = 20
    static let trailing: CGFloat = 50
    static let otherWidth: CGFloat = 84
    public static let otherGap: CGFloat = 12
    static let desktopArea: CGFloat = 34
    static let widest: CGFloat = 220

    public enum Hit: Equatable { case tab(Int), close(Int), plus, other, desktop, empty }

    public let width: CGFloat
    public let count: Int
    public let tabWidth: CGFloat
    public let hasOther: Bool

    public init(width: CGFloat, count: Int, hasOther: Bool = false) {
        self.hasOther = hasOther
        self.width = width
        self.count = count
        let room = width - Self.leading - Self.plusSize - Self.trailing
            - (hasOther ? Self.otherWidth + Self.otherGap : 0)
        tabWidth = max(min(Self.widest, (room / CGFloat(max(count, 1))).rounded(.down)), 1)
    }

    public func tab(_ index: Int) -> CGRect {
        CGRect(x: Self.leading + CGFloat(index) * tabWidth, y: 2, width: tabWidth, height: Self.height - 2)
    }

    public var plus: CGRect {
        CGRect(x: tab(count).minX + 6, y: (Self.height - Self.plusSize) / 2 + 1, width: Self.plusSize, height: Self.plusSize)
    }

    public var other: CGRect? {
        guard hasOther else { return nil }
        return CGRect(x: width - Self.desktopArea - Self.otherWidth, y: 2, width: Self.otherWidth, height: Self.height - 2)
    }

    public var desktop: CGRect {
        CGRect(x: width - 7 - Self.plusSize, y: (Self.height - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public func showsClose(isActive: Bool, isHovered: Bool) -> Bool {
        tabWidth >= 100 || tabWidth >= 64 && (isActive || isHovered)
    }

    public var showsName: Bool { tabWidth >= 64 }
    public var iconInset: CGFloat { tabWidth >= 100 ? 10 : 7 }
    public var closeInset: CGFloat { tabWidth >= 100 ? 23 : 19 }

    public func closeButton(_ index: Int) -> CGRect {
        let frame = tab(index)
        return CGRect(x: frame.maxX - closeInset, y: frame.midY - 8, width: 16, height: 16)
    }

    private func fullHeight(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 0, width: rect.width, height: Self.height)
    }

    public func hit(_ point: CGPoint, activeIndex: Int?) -> Hit {
        if point.x >= width - Self.desktopArea { return .desktop }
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
