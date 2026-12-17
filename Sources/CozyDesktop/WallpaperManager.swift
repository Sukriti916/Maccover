import AppKit

struct WallpaperSpec: Identifiable {
    let id: String
    let title: String
    let fileName: String
}

struct WallpaperThumb: Identifiable {
    let id: String
    let title: String
    let image: NSImage?
}

enum WallpaperError: LocalizedError {
    case missingFile
    case nothingSaved
    case restoreFailed

    var errorDescription: String? {
        switch self {
        case .missingFile:
            return "That wallpaper is not in the app bundle."
        case .nothingSaved:
            return "CozyDesktop has not changed the wallpaper on this Mac yet."
        case .restoreFailed:
            return "The original wallpaper file could not be found."
        }
    }
}

enum WallpaperManager {
    static let catalog: [WallpaperSpec] = [
        WallpaperSpec(id: "aurora-lake", title: "Aurora Lake", fileName: "aurora-lake.jpg"),
        WallpaperSpec(id: "by-the-fire", title: "By the Fire", fileName: "by-the-fire.jpg"),
        WallpaperSpec(id: "cabin-light", title: "Cabin Light", fileName: "cabin-light.jpg"),
        WallpaperSpec(id: "lantern-path", title: "Lantern Path", fileName: "lantern-path.jpg"),
        WallpaperSpec(id: "rain-glasshouse", title: "Rain Glasshouse", fileName: "rain-glasshouse.jpg"),
        WallpaperSpec(id: "snowbound-bookshop", title: "Snowbound Bookshop", fileName: "snowbound-bookshop.jpg")
    ]

    static func fileURL(for spec: WallpaperSpec) -> URL? {
        if let bundled = Bundle.main.url(forResource: spec.id, withExtension: "jpg", subdirectory: "Wallpapers") {
            return bundled
        }
        let besideBundle = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Wallpapers")
            .appendingPathComponent(spec.fileName)
        if FileManager.default.fileExists(atPath: besideBundle.path) {
            return besideBundle
        }
        return nil
    }

    static func thumbnail(for spec: WallpaperSpec, width: CGFloat) -> NSImage? {
        guard let url = fileURL(for: spec), let source = NSImage(contentsOf: url) else { return nil }
        let sourceSize = source.size
        guard sourceSize.width > 1, sourceSize.height > 1 else { return nil }
        let height = width * (sourceSize.height / sourceSize.width)
        let target = NSSize(width: width, height: height)
        return NSImage(size: target, flipped: false) { rect in
            source.draw(in: rect, from: NSRect(origin: .zero, size: sourceSize), operation: .copy, fraction: 1)
            return true
        }
    }

    static func apply(_ spec: WallpaperSpec) throws {
        guard let url = fileURL(for: spec) else { throw WallpaperError.missingFile }
        try setDesktop(url)
    }

    static func setDesktop(_ url: URL) throws {
        rememberOriginalsIfNeeded()
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .allowClipping: true,
            .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
            .fillColor: NSColor.black
        ]
        for screen in NSScreen.screens {
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
        }
    }

    static func restoreOriginals() throws {
        guard let saved = UserDefaults.standard.dictionary(forKey: DefaultsKey.originals) as? [String: String],
              !saved.isEmpty else {
            throw WallpaperError.nothingSaved
        }
        var restored = 0
        for screen in NSScreen.screens {
            let key = String(screen.cozyDisplayID)
            guard let stored = saved[key], let url = URL(string: stored) else { continue }
            let exists = FileManager.default.fileExists(atPath: url.path)
            if !exists { continue }
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            restored += 1
        }
        if restored == 0 { throw WallpaperError.restoreFailed }
    }

    /// Persists each screen's current desktop URL the first time CozyDesktop changes it.
    static func rememberOriginalsIfNeeded() {
        let defaults = UserDefaults.standard
        var saved = defaults.dictionary(forKey: DefaultsKey.originals) as? [String: String] ?? [:]
        var changed = false
        for screen in NSScreen.screens {
            let key = String(screen.cozyDisplayID)
            if saved[key] != nil { continue }
            if let url = NSWorkspace.shared.desktopImageURL(for: screen) {
                saved[key] = url.absoluteString
                changed = true
            }
        }
        if changed {
            defaults.set(saved, forKey: DefaultsKey.originals)
        }
    }
}
