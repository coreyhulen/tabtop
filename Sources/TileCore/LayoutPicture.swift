// SPDX-License-Identifier: MIT

import CoreGraphics

extension LayoutKind {
    public func picture(in area: CGRect, gap: CGFloat) -> [CGRect] {
        var layout = TabLayout(kind: self)
        layout.gap = gap
        layout.slots = (0..<capacity).map { [WindowID($0)] }
        let frames = layout.frames(in: area, setup: "", present: { _ in true }, minimum: { _ in .zero })
        return frames.sorted { $0.key < $1.key }.map(\.value)
    }
}
