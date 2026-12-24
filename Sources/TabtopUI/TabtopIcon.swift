// SPDX-License-Identifier: MIT

import AppKit
import TileCore

enum TabtopIcon {
    struct Shape {
        let tab: CGRect
        let body: CGRect
        let column: ClosedRange<CGFloat>
        let row: ClosedRange<CGFloat>
        let tabCorner: CGFloat
        let foot: CGFloat
        let corner: CGFloat

        var outline: CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: tab.midX, y: tab.minY))
            path.addArc(tangent1End: CGPoint(x: tab.maxX, y: tab.minY), tangent2End: CGPoint(x: tab.maxX, y: body.minY), radius: tabCorner)
            path.addArc(tangent1End: CGPoint(x: tab.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.minY), radius: foot)
            path.addArc(tangent1End: CGPoint(x: body.maxX, y: body.minY), tangent2End: CGPoint(x: body.maxX, y: body.maxY), radius: corner)
            path.addArc(tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.maxY), radius: corner)
            path.addArc(tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX, y: body.minY), radius: corner)
            path.addArc(tangent1End: CGPoint(x: body.minX, y: body.minY), tangent2End: CGPoint(x: tab.minX, y: body.minY), radius: corner)
            path.addArc(tangent1End: CGPoint(x: tab.minX, y: body.minY), tangent2End: CGPoint(x: tab.minX, y: tab.minY), radius: foot)
            path.addArc(tangent1End: CGPoint(x: tab.minX, y: tab.minY), tangent2End: CGPoint(x: tab.midX, y: tab.minY), radius: tabCorner)
            path.closeSubpath()
            return path
        }

        var windows: CGPath {
            let gaps = CGMutablePath()
            gaps.addRect(CGRect(x: column.lowerBound, y: body.minY, width: column.upperBound - column.lowerBound, height: body.height))
            gaps.addRect(CGRect(x: column.upperBound, y: row.lowerBound, width: body.maxX - column.upperBound, height: row.upperBound - row.lowerBound))
            return outline.subtracting(gaps)
        }
    }

    static let large = Shape(tab: CGRect(x: 320, y: 252, width: 384, height: 182), body: CGRect(x: 196, y: 434, width: 632, height: 352),
                             column: 540...580, row: 590...630, tabCorner: 64, foot: 50, corner: 44)
    static let small = Shape(tab: CGRect(x: 320, y: 192, width: 384, height: 192), body: CGRect(x: 192, y: 384, width: 640, height: 448),
                             column: 512...576, row: 576...640, tabCorner: 64, foot: 32, corner: 40)
    static let menuBar = Shape(tab: CGRect(x: 5, y: 3, width: 8, height: 3), body: CGRect(x: 2, y: 6, width: 14, height: 9),
                               column: 9...10, row: 10...11, tabCorner: 1.5, foot: 1, corner: 1.25)

    static let iconSetFiles: [(name: String, pixels: Int)] = [16, 32, 128, 256, 512].flatMap {
        [("icon_\($0)x\($0).png", $0), ("icon_\($0)x\($0)@2x.png", $0 * 2)]
    }

    static func draw(in context: CGContext, pixels: Int) {
        let isSmall = pixels <= 32
        let scale = CGFloat(pixels) / 1024
        let plate = isSmall ? CGRect(x: 64, y: 64, width: 896, height: 896) : CGRect(x: 100, y: 100, width: 824, height: 824)
        let round = CGPath(roundedRect: plate, cornerWidth: plate.width * 0.225, cornerHeight: plate.width * 0.225, transform: nil)
        let colors = [RGB(hex: "#E38445")!, RGB(hex: "#BC5A20")!].map(\.nsColor.cgColor)
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)
        context.addPath(round)
        context.clip()
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: plate.minY), end: CGPoint(x: 0, y: plate.maxY), options: [])
        if !isSmall {
            context.addPath(round)
            context.setStrokeColor(NSColor(white: 1, alpha: 0.18).cgColor)
            context.setLineWidth(12)
            context.strokePath()
        }
        context.addPath((isSmall ? small : large).windows)
        context.setFillColor(RGB(hex: "#1B1F22")!.nsColor.cgColor)
        context.fillPath()
        context.restoreGState()
    }

    static func bitmap(pixels: Int) -> NSBitmapImageRep {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(in: context, pixels: pixels)
        return NSBitmapImageRep(cgImage: context.makeImage()!)
    }

    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: CGSize(width: size, height: size))
        for scale in 1...2 {
            let picture = bitmap(pixels: Int(size) * scale)
            picture.size = image.size
            image.addRepresentation(picture)
        }
        return image
    }

    static func menuBarImage() -> NSImage {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(menuBar.windows)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Tabtop"
        return image
    }
}
