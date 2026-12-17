import AppKit
import CoreImage

enum TimeOfDayPhase: String, CaseIterable, Identifiable {
    case morning
    case day
    case evening
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: return "Morning"
        case .day: return "Day"
        case .evening: return "Evening"
        case .night: return "Night"
        }
    }

    /// Local clock. Morning 05:30–11:00, day 11:00–16:30, evening 16:30–20:00, otherwise night.
    static func fromClock(_ date: Date = Date()) -> TimeOfDayPhase {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if minutes >= 330 && minutes < 660 { return .morning }
        if minutes >= 660 && minutes < 990 { return .day }
        if minutes >= 990 && minutes < 1200 { return .evening }
        return .night
    }
}

enum WalkerDensity: String, CaseIterable, Identifiable {
    case few
    case normal
    case lively

    var id: String { rawValue }

    var title: String {
        switch self {
        case .few: return "Few"
        case .normal: return "Normal"
        case .lively: return "Lively"
        }
    }

    var crowding: Double {
        switch self {
        case .few: return 0.5
        case .normal: return 1
        case .lively: return 1.7
        }
    }
}

enum TimeOfDayChoice: String, CaseIterable, Identifiable {
    case auto
    case morning
    case day
    case evening
    case night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .morning: return "Morning"
        case .day: return "Day"
        case .evening: return "Evening"
        case .night: return "Night"
        }
    }

    func resolve(_ date: Date = Date()) -> TimeOfDayPhase {
        switch self {
        case .auto: return .fromClock(date)
        case .morning: return .morning
        case .day: return .day
        case .evening: return .evening
        case .night: return .night
        }
    }
}

/// Grades bundled wallpapers once per time of day and keeps the JPEGs in Application Support.
enum TimeWallpaper {
    static func cachedFile(for spec: WallpaperSpec, phase: TimeOfDayPhase) -> URL? {
        let destination = cacheURL(spec: spec, phase: phase)
        if FileManager.default.fileExists(atPath: destination.path) {
            return destination
        }
        guard let sourceURL = WallpaperManager.fileURL(for: spec) else { return nil }
        guard let source = CIImage(contentsOf: sourceURL) else { return sourceURL }
        let graded = grade(source, phase: phase)
        let context = CIContext(options: nil)
        guard let rendered = context.createCGImage(graded, from: graded.extent) else { return sourceURL }
        let decorated = decorate(rendered, phase: phase)
        guard let data = jpegData(decorated) else { return sourceURL }
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
            return destination
        } catch {
            return sourceURL
        }
    }

    private static func cacheURL(spec: WallpaperSpec, phase: TimeOfDayPhase) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base
            .appendingPathComponent("CozyDesktop", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
            .appendingPathComponent("\(spec.id)-\(phase.rawValue)-v1.jpg")
    }

    private static func grade(_ image: CIImage, phase: TimeOfDayPhase) -> CIImage {
        var output = image
        let brightness: Double
        let contrast: Double
        let saturation: Double
        let kelvin: CGFloat
        switch phase {
        case .morning:
            brightness = 0.04
            contrast = 1.04
            saturation = 0.92
            kelvin = 4800
        case .day:
            brightness = 0.07
            contrast = 1.06
            saturation = 1.0
            kelvin = 6500
        case .evening:
            brightness = -0.02
            contrast = 1.05
            saturation = 1.08
            kelvin = 3800
        case .night:
            brightness = -0.12
            contrast = 1.08
            saturation = 0.78
            kelvin = 9800
        }
        if let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(output, forKey: kCIInputImageKey)
            controls.setValue(brightness, forKey: kCIInputBrightnessKey)
            controls.setValue(contrast, forKey: kCIInputContrastKey)
            controls.setValue(saturation, forKey: kCIInputSaturationKey)
            output = controls.outputImage ?? output
        }
        if let temperature = CIFilter(name: "CITemperatureAndTint") {
            temperature.setValue(output, forKey: kCIInputImageKey)
            temperature.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            temperature.setValue(CIVector(x: kelvin, y: 0), forKey: "inputTargetNeutral")
            output = temperature.outputImage ?? output
        }
        if phase == .evening || phase == .night, let vignette = CIFilter(name: "CIVignette") {
            vignette.setValue(output, forKey: kCIInputImageKey)
            vignette.setValue(phase == .night ? 1.15 : 0.65, forKey: kCIInputIntensityKey)
            vignette.setValue(phase == .night ? 1.5 : 1.15, forKey: kCIInputRadiusKey)
            output = vignette.outputImage ?? output
        }
        return output
    }

    private static func decorate(_ image: CGImage, phase: TimeOfDayPhase) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 8, height > 8 else { return image }
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        if phase == .evening || phase == .night {
            let glow = phase == .night ? CGFloat(0.16) : CGFloat(0.22)
            if let top = CGColor(colorSpace: space, components: [1, 0.72, 0.35, 0]),
               let bottom = CGColor(colorSpace: space, components: [1, 0.62, 0.28, glow]) {
                let locations: [CGFloat] = [0, 1]
                locations.withUnsafeBufferPointer { buffer in
                    guard let gradient = CGGradient(colorsSpace: space, colors: [bottom, top] as CFArray, locations: buffer.baseAddress) else { return }
                    ctx.drawLinearGradient(
                        gradient,
                        start: CGPoint(x: 0, y: 0),
                        end: CGPoint(x: 0, y: CGFloat(height) * 0.42),
                        options: []
                    )
                }
            }
            let spots = phase == .night ? 7 : 4
            for index in 0..<spots {
                let x = CGFloat(width) * (0.12 + CGFloat(index) * 0.12)
                let y = CGFloat(height) * (0.18 + CGFloat(index % 3) * 0.06)
                ctx.setFillColor(CGColor(colorSpace: space, components: [1, 0.72, 0.32, phase == .night ? 0.07 : 0.05]) ?? cozyRGBA(1, 0.7, 0.3, 0.05))
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: CGFloat(width) * 0.08, height: CGFloat(height) * 0.05))
            }
        }
        if phase == .night {
            var rng = 19
            ctx.setFillColor(CGColor(colorSpace: space, components: [1, 1, 1, 0.55]) ?? cozyRGBA(1, 1, 1, 0.55))
            for _ in 0..<70 {
                rng = (rng * 1103515245 + 12345) & 0x7fffffff
                let x = CGFloat(rng % width)
                rng = (rng * 1103515245 + 12345) & 0x7fffffff
                let y = CGFloat(height) * 0.55 + CGFloat(rng % Int(CGFloat(height) * 0.42))
                let size = CGFloat(1 + (rng % 2))
                ctx.fillEllipse(in: CGRect(x: x, y: y, width: size, height: size))
            }
        }
        return ctx.makeImage() ?? image
    }

    private static func jpegData(_ image: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84])
    }
}
