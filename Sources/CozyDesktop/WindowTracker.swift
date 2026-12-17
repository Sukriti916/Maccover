import AppKit
import CoreGraphics

struct TrackedFrame {
    var id: CGWindowID
    var local: CGRect
    var velocity: CGVector
    var isShake: Bool
}

struct WindowSnapshot {
    var frames: [CGDirectDisplayID: [TrackedFrame]]
    var fullscreen: Bool
}

/// Reads on-screen window frames for snow ledges. Geometry stays on device and is never uploaded.
final class WindowTracker {
    private struct MotionSample {
        var origin: CGPoint
        var time: TimeInterval
        var velocity: CGVector
    }

    private var history: [CGWindowID: MotionSample] = [:]

    private static func windowDictionaries() -> [[String: Any]] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let raw = CGWindowListCopyWindowInfo(options, kCGNullWindowID) else { return [] }
        if let typed = raw as? [[String: Any]] {
            return typed
        }
        var parsed: [[String: Any]] = []
        let array = raw as NSArray
        for case let item as NSDictionary in array {
            if let entry = item as? [String: Any] {
                parsed.append(entry)
                continue
            }
            var entry: [String: Any] = [:]
            for case let key as String in item {
                if let value = item[key] {
                    entry[key] = value
                }
            }
            if !entry.isEmpty {
                parsed.append(entry)
            }
        }
        return parsed
    }

    func poll(now: TimeInterval) -> WindowSnapshot {
        var frames: [CGDirectDisplayID: [TrackedFrame]] = [:]
        for screen in NSScreen.screens {
            frames[screen.cozyDisplayID] = []
        }
        let list = Self.windowDictionaries()
        if list.isEmpty && CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) == nil {
            history.removeAll()
            return WindowSnapshot(frames: frames, fullscreen: false)
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        var seen = Set<CGWindowID>()
        var fullscreen = false

        for info in list {
            guard let windowID = cozyWindowID(info[kCGWindowNumber as String]) else { continue }
            let pid = Int32(cozyInt(info[kCGWindowOwnerPID as String]) ?? -1)
            if pid == myPID { continue }
            let layer = cozyInt(info[kCGWindowLayer as String]) ?? 0
            let alpha = Double(cozyNumber(info[kCGWindowAlpha as String]))
            let alphaMissing = info[kCGWindowAlpha as String] == nil
            if !alphaMissing && alpha < 0.05 { continue }
            let name = info[kCGWindowName as String] as? String ?? ""
            if name == "CozyDesktop Overlay" { continue }
            let owner = info[kCGWindowOwnerName as String] as? String ?? ""
            guard let quartz = cozyQuartzBounds(from: info) else { continue }
            let global = cozyAppKitFrame(fromQuartz: quartz)

            if let frontPID = frontPID, pid == frontPID, layer == 0 {
                for screen in NSScreen.screens {
                    let screenFrame = screen.frame
                    let coversX = abs(global.minX - screenFrame.minX) < 24 && global.width >= screenFrame.width - 16
                    let coversY = abs(global.minY - screenFrame.minY) < 24 && global.height >= screenFrame.height - 16
                    if coversX && coversY {
                        fullscreen = true
                    }
                }
            }

            if layer == dockLevel || owner == "Dock" || owner == "Window Server" { continue }
            if layer != 0 { continue }
            if global.width < 100 || global.height < 48 { continue }
            guard let screen = cozyScreen(forGlobalFrame: global) else { continue }
            let screenFrame = screen.frame
            if global.width >= screenFrame.width * 0.92 && global.height >= screenFrame.height * 0.92 { continue }
            let intersection = global.intersection(screenFrame)
            if intersection.width < 80 || intersection.height < 40 { continue }

            let local = global.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
            let motion = updateMotion(id: windowID, origin: global.origin, now: now)
            seen.insert(windowID)
            let tracked = TrackedFrame(id: windowID, local: local, velocity: motion.velocity, isShake: motion.isShake)
            frames[screen.cozyDisplayID, default: []].append(tracked)
        }

        history = history.filter { seen.contains($0.key) }
        return WindowSnapshot(frames: frames, fullscreen: fullscreen)
    }

    private func updateMotion(id: CGWindowID, origin: CGPoint, now: TimeInterval) -> (velocity: CGVector, isShake: Bool) {
        guard let previous = history[id] else {
            history[id] = MotionSample(origin: origin, time: now, velocity: .zero)
            return (.zero, false)
        }
        let dt = now - previous.time
        if dt > 0.25 || dt <= 0 {
            history[id] = MotionSample(origin: origin, time: now, velocity: .zero)
            return (.zero, false)
        }
        let vx = (origin.x - previous.origin.x) / CGFloat(dt)
        let vy = (origin.y - previous.origin.y) / CGFloat(dt)
        let speed = hypot(vx, vy)
        let reversedX = vx * previous.velocity.dx < 0 && abs(vx) > 280
        let reversedY = vy * previous.velocity.dy < 0 && abs(vy) > 280
        let shake = speed > 1100 || ((reversedX || reversedY) && speed > 480)
        let velocity = CGVector(dx: vx, dy: vy)
        history[id] = MotionSample(origin: origin, time: now, velocity: velocity)
        return (velocity, shake)
    }
}
