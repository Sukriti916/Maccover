import CoreGraphics

/// Eight snow sprites rendered once at 2x. The hot loop only draws these images.
final class SnowflakeAtlas {
    static let shared = SnowflakeAtlas()

    let images: [CGImage]

    private init() {
        let space = CGColorSpaceCreateDeviceRGB()
        images = SnowflakeAtlas.build(space: space)
    }

    private static func build(space: CGColorSpace) -> [CGImage] {
        var built: [CGImage] = []
        if let image = powder(space: space, pixels: 64, core: 0.95, edge: 0.22) { built.append(image) }
        if let image = powder(space: space, pixels: 80, core: 0.82, edge: 0.16) { built.append(image) }
        if let image = crystal(space: space, pixels: 96, seed: 11) { built.append(image) }
        if let image = crystal(space: space, pixels: 112, seed: 29) { built.append(image) }
        if let image = crystal(space: space, pixels: 88, seed: 47) { built.append(image) }
        if let image = tuft(space: space, pixels: 84, seed: 5) { built.append(image) }
        if let image = tuft(space: space, pixels: 104, seed: 19) { built.append(image) }
        if let image = bokeh(space: space, pixels: 128) { built.append(image) }
        return built
    }

    func image(at index: Int) -> CGImage? {
        guard !images.isEmpty else { return nil }
        let wrapped = ((index % images.count) + images.count) % images.count
        return images[wrapped]
    }

    private static func makeContext(space: CGColorSpace, pixels: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: pixels * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    private static func color(space: CGColorSpace, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> CGColor? {
        CGColor(colorSpace: space, components: [red, green, blue, alpha])
    }

    private static func powder(space: CGColorSpace, pixels: Int, core: CGFloat, edge: CGFloat) -> CGImage? {
        guard let ctx = makeContext(space: space, pixels: pixels),
              let inner = color(space: space, 1, 0.99, 0.97, core),
              let mid = color(space: space, 0.86, 0.93, 1, edge),
              let outer = color(space: space, 0.75, 0.86, 1, 0) else { return nil }
        let radius = CGFloat(pixels) * 0.48
        radial(space: space, ctx, colors: [inner, mid, outer], radius: radius, center: CGPoint(x: CGFloat(pixels) * 0.5, y: CGFloat(pixels) * 0.5))
        return ctx.makeImage()
    }

    private static func bokeh(space: CGColorSpace, pixels: Int) -> CGImage? {
        guard let ctx = makeContext(space: space, pixels: pixels),
              let inner = color(space: space, 1, 0.99, 0.98, 0.38),
              let mid = color(space: space, 0.9, 0.95, 1, 0.16),
              let outer = color(space: space, 0.8, 0.88, 1, 0),
              let spark = color(space: space, 1, 1, 1, 0.22) else { return nil }
        let midPoint = CGFloat(pixels) * 0.5
        radial(space: space, ctx, colors: [inner, mid, outer], radius: CGFloat(pixels) * 0.48, center: CGPoint(x: midPoint, y: midPoint))
        radial(space: space, ctx, colors: [spark, outer], radius: CGFloat(pixels) * 0.22, center: CGPoint(x: midPoint - 6, y: midPoint + 4))
        return ctx.makeImage()
    }

    private static func tuft(space: CGColorSpace, pixels: Int, seed: Int) -> CGImage? {
        guard let ctx = makeContext(space: space, pixels: pixels),
              let inner = color(space: space, 1, 0.98, 0.96, 0.88),
              let mid = color(space: space, 0.9, 0.95, 1, 0.28),
              let outer = color(space: space, 0.78, 0.88, 1, 0) else { return nil }
        var rng = seed * 17 + 3
        let midPoint = CGFloat(pixels) * 0.5
        for _ in 0..<6 {
            rng = (rng * 1103515245 + 12345) & 0x7fffffff
            let ox = CGFloat((rng % 21) - 10)
            rng = (rng * 1103515245 + 12345) & 0x7fffffff
            let oy = CGFloat((rng % 21) - 10)
            rng = (rng * 1103515245 + 12345) & 0x7fffffff
            let radius = CGFloat(pixels) * (0.16 + CGFloat(rng % 10) / 80)
            radial(space: space, ctx, colors: [inner, mid, outer], radius: radius, center: CGPoint(x: midPoint + ox, y: midPoint + oy))
        }
        return ctx.makeImage()
    }

    private static func crystal(space: CGColorSpace, pixels: Int, seed: Int) -> CGImage? {
        guard let ctx = makeContext(space: space, pixels: pixels),
              let arm = color(space: space, 0.97, 0.99, 1, 0.92),
              let branch = color(space: space, 0.82, 0.9, 1, 0.75),
              let glow = color(space: space, 1, 1, 1, 0.55),
              let clear = color(space: space, 0.8, 0.9, 1, 0) else { return nil }
        let midPoint = CGFloat(pixels) * 0.5
        radial(space: space, ctx, colors: [glow, clear], radius: CGFloat(pixels) * 0.16, center: CGPoint(x: midPoint, y: midPoint))
        ctx.saveGState()
        ctx.translateBy(x: midPoint, y: midPoint)
        ctx.setLineCap(.round)
        let reach = CGFloat(pixels) * 0.42
        var rng = seed
        for armIndex in 0..<6 {
            rng = (rng * 1103515245 + 12345) & 0x7fffffff
            let length = reach * (0.86 + CGFloat(rng % 8) / 40)
            ctx.saveGState()
            ctx.rotate(by: CGFloat(armIndex) * (CGFloat.pi / 3))
            ctx.setStrokeColor(arm)
            ctx.setLineWidth(1.35)
            ctx.beginPath()
            ctx.move(to: .zero)
            ctx.addLine(to: CGPoint(x: 0, y: length))
            ctx.strokePath()
            ctx.setStrokeColor(branch)
            ctx.setLineWidth(0.9)
            ctx.beginPath()
            for branchIndex in 0..<3 {
                let y = length * (0.32 + CGFloat(branchIndex) * 0.2)
                let spread = length * (0.16 + CGFloat(branchIndex) * 0.03)
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: spread, y: y + spread * 0.55))
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: -spread, y: y + spread * 0.55))
            }
            ctx.strokePath()
            ctx.setFillColor(arm)
            ctx.fillEllipse(in: CGRect(x: -1.3, y: length - 1.6, width: 2.6, height: 2.6))
            ctx.restoreGState()
        }
        ctx.setFillColor(glow)
        ctx.fillEllipse(in: CGRect(x: -2.2, y: -2.2, width: 4.4, height: 4.4))
        ctx.restoreGState()
        return ctx.makeImage()
    }

    private static func radial(space: CGColorSpace, _ ctx: CGContext, colors: [CGColor], radius: CGFloat, center: CGPoint) {
        let locations: [CGFloat]
        if colors.count == 3 {
            locations = [0, 0.42, 1]
        } else {
            locations = [0, 1]
        }
        locations.withUnsafeBufferPointer { buffer in
            guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: buffer.baseAddress) else { return }
            ctx.drawRadialGradient(
                gradient,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius,
                options: []
            )
        }
    }
}
