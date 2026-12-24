// SPDX-License-Identifier: MIT

import CoreGraphics

extension LayoutKind {
    public func picture(in area: CGRect, gap: CGFloat) -> [CGRect] {
        var layout = TabLayout(kind: self)
        layout.gap = gap
        layout.slots = (0..<capacity).map { [WindowID($0)] }
        return layout.areas(in: area, setup: "", present: { _ in true }, minimum: { _ in .zero }).map(\.frame)
    }
}
