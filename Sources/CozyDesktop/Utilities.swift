import AppKit
import CoreGraphics

enum DefaultsKey {
    static let enabled = "cozy.enabled"
    static let battery = "cozy.batterySaver"
    static let pauseFullscreen = "cozy.pauseFullscreen"
    static let sound = "cozy.sound"
    static let scene = "cozy.scene"
    static let intensity = "cozy.intensity"
    static let wind = "cozy.wind"
    static let fairy = "cozy.fairy"
    static let fairyMode = "cozy.fairyMode"
    static let fire = "cozy.fire"
    static let matchWeather = "cozy.weather.match"
    static let cityName = "cozy.city.name"
    static let cityLat = "cozy.city.lat"
    static let cityLon = "cozy.city.lon"
    static let originals = "cozy.wallpapers.originals"
    static let wallpaper = "cozy.wallpapers.selected"
    static let licenseKey = "cozy.license.key"
    static let licenseInstance = "cozy.license.instance"
    static let licenseActive = "cozy.license.active"
    static let walkers = "cozy.walkers"
    static let walkerDensity = "cozy.walkerDensity"
    static let timeChoice = "cozy.timeChoice"
    static let dynamicWallpaper = "cozy.dynamicWallpaper"
}

func cozyRGBA(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat) -> CGColor {
    NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha).cgColor
}

func cozyClamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
    if value < lower { return lower }
    if value > upper { return upper }
    return value
}

func cozyClampDouble(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
    if value < lower { return lower }
    if value > upper { return upper }
    return value
}

extension NSScreen {
    /// Quartz display id. `NSScreen` has no stable displayID property on the macOS 13 SDK.
    var cozyDisplayID: CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = deviceDescription[key] as? NSNumber {
            return CGDirectDisplayID(number.uint32Value)
        }
        return 0
    }
}

func cozyNumber(_ value: Any?) -> CGFloat {
    if let number = value as? NSNumber {
        return CGFloat(number.doubleValue)
    }
    if let number = value as? Double {
        return CGFloat(number)
    }
    if let number = value as? Int {
        return CGFloat(number)
    }
    return 0
}

func cozyWindowID(_ value: Any?) -> CGWindowID? {
    if let number = value as? NSNumber {
        return CGWindowID(number.uint32Value)
    }
    if let number = value as? UInt32 {
        return number
    }
    if let number = value as? Int {
        return CGWindowID(number)
    }
    return nil
}

func cozyInt(_ value: Any?) -> Int? {
    if let number = value as? NSNumber {
        return number.intValue
    }
    if let number = value as? Int {
        return number
    }
    return nil
}

func cozyQuartzBounds(from info: [String: Any]) -> CGRect? {
    let raw = info[kCGWindowBounds as String]
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
    if let dict = raw as? [String: Any] {
        x = cozyNumber(dict["X"])
        y = cozyNumber(dict["Y"])
        width = cozyNumber(dict["Width"])
        height = cozyNumber(dict["Height"])
    } else if let dict = raw as? NSDictionary {
        x = cozyNumber(dict["X"])
        y = cozyNumber(dict["Y"])
        width = cozyNumber(dict["Width"])
        height = cozyNumber(dict["Height"])
    } else {
        return nil
    }
    if width < 1 || height < 1 { return nil }
    return CGRect(x: x, y: y, width: width, height: height)
}

/// CGWindowList is top-left on the primary display, y down. AppKit is bottom-left, y up.
func cozyAppKitFrame(fromQuartz quartz: CGRect) -> CGRect {
    let primary = NSScreen.screens.first { $0.cozyDisplayID == CGMainDisplayID() } ?? NSScreen.screens.first
    let height = primary?.frame.height ?? quartz.height
    return CGRect(
        x: quartz.origin.x,
        y: height - quartz.origin.y - quartz.height,
        width: quartz.width,
        height: quartz.height
    )
}

func cozyScreen(containing point: CGPoint) -> NSScreen? {
    for screen in NSScreen.screens where screen.frame.contains(point) {
        return screen
    }
    return nil
}

func cozyScreen(forGlobalFrame frame: CGRect) -> NSScreen? {
    var best: NSScreen?
    var bestArea: CGFloat = 0
    for screen in NSScreen.screens {
        let intersection = screen.frame.intersection(frame)
        let area = max(0, intersection.width) * max(0, intersection.height)
        if area > bestArea {
            bestArea = area
            best = screen
        }
    }
    return best
}
