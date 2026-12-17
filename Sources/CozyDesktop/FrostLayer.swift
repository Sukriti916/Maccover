import AppKit
import CoreGraphics

/// Edge frost painted into a half-resolution bitmap. Scraping clears pixels; a double-click thaws it.
final class FrostLayer {
    private var context: CGContext?
    private var pixelWidth = 0
    private var pixelHeight = 0
    private let scale: CGFloat = 0.45

    func seed(size: CGSize) {
        ensure(size: size)
        guard let context = context else { return }
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
        drawEdgeFades(context)
        drawCrystals(context)
    }

    func clear() {
        guard let context = context else { return }
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
    }

    func scrape(_ point: CGPoint) {
        guard let context = context else { return }
        let px = point.x * scale
        let py = point.y * scale
        let radius = 48 * scale
        context.saveGState()
        context.setBlendMode(.clear)
        context.setFillColor(cozyRGBA(0, 0, 0, 0))
        context.fillEllipse(in: CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2))
        context.restoreGState()
    }

    func draw(in ctx: CGContext, bounds: CGRect) {
        guard pixelWidth > 1, let image = context?.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: bounds)
        ctx.restoreGState()
    }

    private func ensure(size: CGSize) {
        let width = max(2, Int(size.width * scale))
        let height = max(2, Int(size.height * scale))
        if width == pixelWidth && height == pixelHeight && context != nil { return }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            context = nil
            return
        }
        context = ctx
        pixelWidth = width
        pixelHeight = height
    }

    private func drawEdgeFades(_ context: CGContext) {
        let width = CGFloat(pixelWidth)
        let height = CGFloat(pixelHeight)
        fade(context, from: CGPoint(x: width * 0.5, y: 0), to: CGPoint(x: width * 0.5, y: height * 0.24))
        fade(context, from: CGPoint(x: width * 0.5, y: height), to: CGPoint(x: width * 0.5, y: height * 0.76))
        fade(context, from: CGPoint(x: 0, y: height * 0.5), to: CGPoint(x: width * 0.2, y: height * 0.5))
        fade(context, from: CGPoint(x: width, y: height * 0.5), to: CGPoint(x: width * 0.8, y: height * 0.5))
    }

    private func fade(_ context: CGContext, from start: CGPoint, to end: CGPoint) {
        let colors = [cozyRGBA(0.82, 0.91, 1, 0.52), cozyRGBA(0.82, 0.91, 1, 0)] as CFArray
        let locations: [CGFloat] = [0, 1]
        locations.withUnsafeBufferPointer { buffer in
            guard let gradient = CGGradient(colorsSpace: cozyDeviceRGBPublic, colors: colors, locations: buffer.baseAddress) else { return }
            context.drawLinearGradient(gradient, start: start, end: end, options: [])
        }
    }

    private func drawCrystals(_ context: CGContext) {
        var rng = SeededRNG(state: 0xC0FFEE)
        let width = pixelWidth
        let height = pixelHeight
        let band = max(8, min(width, height) / 6)
        for _ in 0..<200 {
            let edge = rng.nextInt(4)
            let depth = CGFloat(3 + rng.nextInt(band))
            let point: CGPoint
            switch edge {
            case 0:
                point = CGPoint(x: CGFloat(rng.nextInt(width)), y: depth)
            case 1:
                point = CGPoint(x: CGFloat(rng.nextInt(width)), y: CGFloat(height) - depth)
            case 2:
                point = CGPoint(x: depth, y: CGFloat(rng.nextInt(height)))
            default:
                point = CGPoint(x: CGFloat(width) - depth, y: CGFloat(rng.nextInt(height)))
            }
            let length = CGFloat(7 + rng.nextInt(16))
            let alpha = 0.16 + CGFloat(rng.nextInt(24)) / 100
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            context.rotate(by: CGFloat(rng.nextInt(360)) * CGFloat.pi / 180)
            context.setFillColor(cozyRGBA(0.95, 0.98, 1, alpha))
            context.beginPath()
            context.move(to: CGPoint(x: 0, y: length))
            context.addLine(to: CGPoint(x: length * 0.18, y: 0))
            context.addLine(to: CGPoint(x: -length * 0.18, y: 0))
            context.closePath()
            context.fillPath()
            context.restoreGState()
        }
    }
}

private let cozyDeviceRGBPublic = CGColorSpaceCreateDeviceRGB()

private struct SeededRNG {
    var state: UInt64

    mutating func nextInt(_ upper: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1
        let limit = UInt64(max(upper, 1))
        return Int(state % limit)
    }
}
