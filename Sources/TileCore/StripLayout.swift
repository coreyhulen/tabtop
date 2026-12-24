import CoreGraphics

public struct StripLayout: Equatable {
    public static let height: CGFloat = 36
    static let leading: CGFloat = 10
    static let plusSize: CGFloat = 26
    static let trailing: CGFloat = 40
    static let widest: CGFloat = 220

    public enum Hit: Equatable { case tab(Int), close(Int), plus, empty }

    public let width: CGFloat
    public let count: Int
    public let tabWidth: CGFloat

    public init(width: CGFloat, count: Int) {
        self.width = width
        self.count = count
        let room = width - Self.leading - Self.plusSize - Self.trailing
        tabWidth = max(min(Self.widest, (room / CGFloat(max(count, 1))).rounded(.down)), 1)
    }

    public func tab(_ index: Int) -> CGRect {
        CGRect(x: Self.leading + CGFloat(index) * tabWidth, y: 4, width: tabWidth, height: Self.height - 4)
    }

    public var plus: CGRect {
        CGRect(x: tab(count).minX + 6, y: 6, width: Self.plusSize, height: Self.plusSize)
    }

    public func showsClose(isActive: Bool, isHovered: Bool) -> Bool {
        tabWidth >= 100 || tabWidth >= 64 && (isActive || isHovered)
    }

    public var showsName: Bool { tabWidth >= 64 }
    public var iconInset: CGFloat { tabWidth >= 100 ? 12 : 8 }
    public var closeInset: CGFloat { tabWidth >= 100 ? 26 : 21 }

    public func closeButton(_ index: Int) -> CGRect {
        let frame = tab(index)
        return CGRect(x: frame.maxX - closeInset, y: frame.midY - 9, width: 18, height: 18)
    }

    public func hit(_ point: CGPoint, activeIndex: Int) -> Hit {
        if plus.insetBy(dx: -3, dy: -6).contains(point) { return .plus }
        let index = Int(((point.x - Self.leading) / tabWidth).rounded(.down))
        guard point.x >= Self.leading, index < count else { return .empty }
        if showsClose(isActive: index == activeIndex, isHovered: true),
           closeButton(index).insetBy(dx: -2, dy: -2).contains(point) { return .close(index) }
        return .tab(index)
    }

    public func dropIndex(draggedMidX: CGFloat) -> Int {
        min(max(Int(((draggedMidX - Self.leading) / tabWidth).rounded(.down)), 0), max(count - 1, 0))
    }
}
