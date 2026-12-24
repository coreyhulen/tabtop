import CoreGraphics

/// Finds where to park a window so that only a 1-point sliver stays on screen.
/// All rectangles use the global top-left origin that Accessibility uses.
public enum Parking {
    public static func origin(for window: CGRect, displays: [CGRect]) -> CGPoint {
        guard let home = homeDisplay(for: window, displays: displays) else { return window.origin }
        let bottomRight = CGPoint(x: home.maxX - 1, y: home.maxY - 1)
        let bottomLeft = CGPoint(x: home.minX + 1 - window.width, y: home.maxY - 1)

        // With several displays, a corner can spill onto a neighbor. Use the one that shows least.
        let rightArea = visibleArea(CGRect(origin: bottomRight, size: window.size), displays)
        let leftArea = visibleArea(CGRect(origin: bottomLeft, size: window.size), displays)
        return rightArea <= leftArea ? bottomRight : bottomLeft
    }

    /// The display showing most of the window, or the first display if none shows it.
    static func homeDisplay(for window: CGRect, displays: [CGRect]) -> CGRect? {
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
