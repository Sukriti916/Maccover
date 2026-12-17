import AppKit
import CoreGraphics

/// Owns the click-through overlay windows and the per-screen simulation.
///
/// The windows use `ignoresMouseEvents` so clicks and typing always reach the app underneath.
/// No event tap is installed, so Accessibility permission is not required to pass input through.
/// A listen-only global monitor observes drags when the system allows it. If that monitor is
/// unavailable, the same gestures are read from `NSEvent.mouseLocation` and `pressedMouseButtons`,
/// which any app can poll without Accessibility or Screen Recording.
final class DesktopController {
    let model: AppModel
    let audio = AmbientAudio()
    weak var host: AppDelegate?
    var popover: NSPopover?
    var statusItem: NSStatusItem?

    private let windowTracker = WindowTracker()
    private var windows: [CGDirectDisplayID: NSWindow] = [:]
    private var worlds: [CGDirectDisplayID: ScreenWorld] = [:]
    private var globalMonitor: Any?
    private var clock: CGFloat = 0
    private var lastTick: TimeInterval = 0
    private var buryRemaining: CGFloat = 0
    private var weatherAccum: CGFloat = 0
    private var fullscreenPaused = false
    private var nextFullscreenCheck: TimeInterval = 0
    private var wasFreeze = false
    private var primaryWasDown = false
    private var lastClickTime: TimeInterval = 0
    private var mouseHistory: [(CGPoint, TimeInterval)] = []
    private var lastSwirl: TimeInterval = 0
    private var rolling: RollingSnowball?
    private var pointerVX: CGFloat = 0
    private var pointerVY: CGFloat = 0
    private var lastPointer = CGPoint.zero
    private var lastPointerSample: TimeInterval = 0
    private var timeCheck: CGFloat = 0

    init(model: AppModel) {
        self.model = model
    }

    func installMonitor() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            self?.handleGlobal(event)
        }
    }

    func removeMonitor() {
        if let globalMonitor = globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }

    func layout() {
        var live = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            let id = screen.cozyDisplayID
            live.insert(id)
            let window: NSWindow
            if let existing = windows[id] {
                window = existing
            } else {
                window = makeWindow(for: screen)
                windows[id] = window
            }
            if window.frame != screen.frame {
                window.setFrame(screen.frame, display: false)
            }
            if let view = window.contentView as? OverlayView {
                view.displayID = id
                view.controller = self
            }
            let world = worlds[id] ?? ScreenWorld()
            world.bounds = CGRect(origin: .zero, size: screen.frame.size)
            world.groundY = max(0, screen.visibleFrame.minY - screen.frame.minY)
            worlds[id] = world
        }
        for id in Array(windows.keys) where !live.contains(id) {
            windows[id]?.orderOut(nil)
            windows.removeValue(forKey: id)
            worlds.removeValue(forKey: id)
        }
    }

    func tick(now: TimeInterval) {
        let dt: CGFloat
        if lastTick == 0 {
            dt = 1.0 / 30.0
        } else {
            dt = CGFloat(min(0.05, max(0, now - lastTick)))
        }
        lastTick = now
        clock += dt
        weatherAccum += dt
        if weatherAccum >= 900 {
            weatherAccum = 0
            model.refreshForecastIfNeeded()
        }

        guard model.effectivelyEnabled else {
            fullscreenPaused = false
            buryRemaining = 0
            setVisible(false)
            syncAudio()
            return
        }

        layout()
        syncFreezeEdge()

        if model.pauseInFullscreen && fullscreenPaused && now < nextFullscreenCheck {
            setVisible(false)
            syncAudio()
            return
        }

        let snapshot = windowTracker.poll(now: now)
        if model.pauseInFullscreen {
            fullscreenPaused = snapshot.fullscreen
            if fullscreenPaused {
                nextFullscreenCheck = now + 0.5
            }
        } else {
            fullscreenPaused = false
        }
        if fullscreenPaused {
            setVisible(false)
            syncAudio()
            return
        }

        if buryRemaining > 0 {
            buryRemaining = max(0, buryRemaining - dt)
        }
        setVisible(true)
        let mouse = NSEvent.mouseLocation
        if lastPointerSample > 0 {
            let elapsed = CGFloat(max(0.008, now - lastPointerSample))
            pointerVX = cozyClamp((mouse.x - lastPointer.x) / elapsed, -700, 700)
            pointerVY = cozyClamp((mouse.y - lastPointer.y) / elapsed, -700, 700)
        }
        lastPointer = mouse
        lastPointerSample = now
        timeCheck += dt
        if timeCheck > 120 {
            timeCheck = 0
            model.refreshTimeOfDay()
        }
        notePointer(mouse, now: now)
        if globalMonitor == nil {
            let down = (NSEvent.pressedMouseButtons & 1) != 0
            let option = NSEvent.modifierFlags.contains(.option)
            setPrimary(down: down, option: option, global: NSEvent.mouseLocation, clickCount: 1, now: now)
        }

        var chimed = false
        for (id, world) in worlds {
            if world.step(dt: dt, frames: snapshot.frames[id] ?? [], env: input(for: id)) {
                chimed = true
            }
        }
        if chimed {
            audio.playChime(enabled: model.soundEnabled)
        }
        for window in windows.values {
            window.contentView?.needsDisplay = true
        }
        syncAudio()
    }

    func draw(displayID: CGDirectDisplayID, in ctx: CGContext, bounds: CGRect) {
        ctx.clear(bounds)
        guard model.effectivelyEnabled, !fullscreenPaused, let world = worlds[displayID] else { return }
        world.draw(in: ctx, env: input(for: displayID), rolling: rollingDraw(for: displayID))
    }

    func configurationChanged(sceneDidChange: Bool) {
        if sceneDidChange {
            let intensity = CGFloat(model.intensity)
            for world in worlds.values {
                world.beginScene(model.scene, intensity: intensity)
            }
        }
        runtimeChanged()
    }

    func runtimeChanged() {
        if !model.effectivelyEnabled {
            setVisible(false)
        }
        syncAudio()
        host?.refreshCadence()
    }

    func currentPreferredFPS() -> Double {
        let running = model.effectivelyEnabled && !fullscreenPaused
        if !running { return 2 }
        if model.batterySaver || ProcessInfo.processInfo.isLowPowerModeEnabled {
            return 15
        }
        return 30
    }

    func bury() {
        buryRemaining = 7
        for world in worlds.values {
            world.dumpSnow(amount: 20)
        }
    }

    func sendPlough() {
        for world in worlds.values {
            world.launchPlough()
        }
    }

    func clearSnowmen() {
        rolling = nil
        for world in worlds.values {
            world.clearFigures()
        }
    }

    func resetSnow() {
        rolling = nil
        buryRemaining = 0
        let intensity = CGFloat(model.intensity)
        for world in worlds.values {
            world.resetAll()
            world.beginScene(model.scene, intensity: intensity)
        }
        if model.freezeOn {
            for world in worlds.values {
                world.frost.seed(size: world.bounds.size)
            }
            wasFreeze = true
        }
    }

    func handleGlobal(_ event: NSEvent) {
        let global = NSEvent.mouseLocation
        let option = event.modifierFlags.contains(.option)
        switch event.type {
        case .leftMouseDown:
            setPrimary(down: true, option: option, global: global, clickCount: event.clickCount, now: event.timestamp)
        case .leftMouseDragged:
            setPrimary(down: true, option: option, global: global, clickCount: 0, now: event.timestamp)
        case .leftMouseUp:
            setPrimary(down: false, option: option, global: global, clickCount: event.clickCount, now: event.timestamp)
        default:
            break
        }
    }

    private func syncFreezeEdge() {
        if model.freezeOn && !wasFreeze {
            for world in worlds.values {
                world.frost.seed(size: world.bounds.size)
            }
        } else if !model.freezeOn && wasFreeze {
            for world in worlds.values {
                world.frost.clear()
            }
        }
        wasFreeze = model.freezeOn
    }

    private func syncAudio() {
        let running = model.effectivelyEnabled && !fullscreenPaused
        if running && model.fireplaceOn && model.soundEnabled {
            audio.startFire()
        } else {
            audio.stopFire()
        }
    }

    private func makeInput() -> WorldInput {
        let lowPower = model.batterySaver || ProcessInfo.processInfo.isLowPowerModeEnabled
        return WorldInput(
            scene: model.scene,
            intensity: CGFloat(model.intensity),
            wind: CGFloat(model.wind),
            battery: lowPower,
            fireplace: model.fireplaceOn,
            fairy: model.fairyLightsOn,
            fairyMode: model.fairyMode,
            bury: buryRemaining,
            time: clock,
            freeze: model.freezeOn,
            pointerX: 0,
            pointerY: 0,
            pointerVX: pointerVX,
            pointerVY: pointerVY,
            pointerHere: false,
            walkersOn: model.walkersOn,
            walkerCrowding: CGFloat(model.walkerDensity.crowding),
            phase: model.resolvedPhase
        )
    }

    private func input(for id: CGDirectDisplayID) -> WorldInput {
        var env = makeInput()
        guard let screen = screen(for: id) else { return env }
        let mouse = NSEvent.mouseLocation
        env.pointerX = mouse.x - screen.frame.minX
        env.pointerY = mouse.y - screen.frame.minY
        env.pointerHere = screen.frame.contains(mouse)
        return env
    }

    private func setVisible(_ visible: Bool) {
        for (id, window) in windows {
            if visible {
                if let screen = screen(for: id), window.frame != screen.frame {
                    window.setFrame(screen.frame, display: false)
                }
                if !window.isVisible {
                    window.orderFrontRegardless()
                }
            } else if window.isVisible {
                window.orderOut(nil)
            }
        }
    }

    private func makeWindow(for screen: NSScreen) -> NSWindow {
        let window = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.title = "CozyDesktop Overlay"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isExcludedFromWindowsMenu = true
        window.isMovable = false
        window.isRestorable = false
        window.animationBehavior = .none
        window.canHide = false
        let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.displayID = screen.cozyDisplayID
        view.controller = self
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        return window
    }

    private func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.cozyDisplayID == id }
    }

    private func notePointer(_ global: CGPoint, now: TimeInterval) {
        if model.freezeOn {
            scrape(global)
        }
        if let last = mouseHistory.last, hypot(global.x - last.0.x, global.y - last.0.y) < 3 {
            return
        }
        mouseHistory.append((global, now))
        let cutoff = now - 0.45
        mouseHistory.removeAll { $0.1 < cutoff }
        detectSwirl(now: now)
    }

    private func detectSwirl(now: TimeInterval) {
        guard mouseHistory.count >= 6, now - lastSwirl > 1.5 else { return }
        let first = mouseHistory[0].1
        let duration = now - first
        guard duration > 0.12, duration < 0.5 else { return }
        var reversals = 0
        var lastSign: CGFloat = 0
        var length: CGFloat = 0
        var centroid = CGPoint.zero
        for index in 1..<mouseHistory.count {
            let previous = mouseHistory[index - 1].0
            let point = mouseHistory[index].0
            let dx = point.x - previous.x
            let dy = point.y - previous.y
            length += hypot(dx, dy)
            centroid.x += point.x
            centroid.y += point.y
            let sign: CGFloat
            if abs(dx) > abs(dy) {
                sign = dx >= 0 ? 1.0 : -1.0
            } else {
                sign = dy >= 0 ? 1.0 : -1.0
            }
            if lastSign != 0 && sign != lastSign {
                reversals += 1
            }
            lastSign = sign
        }
        guard reversals >= 3, length > 240 else { return }
        let count = CGFloat(max(mouseHistory.count - 1, 1))
        centroid.x /= count
        centroid.y /= count
        lastSwirl = now
        mouseHistory.removeAll()
        guard let screen = cozyScreen(containing: centroid) else { return }
        let local = CGPoint(x: centroid.x - screen.frame.minX, y: centroid.y - screen.frame.minY)
        worlds[screen.cozyDisplayID]?.burstSnow(at: local, count: model.batterySaver ? 36 : 72)
    }

    private func scrape(_ global: CGPoint) {
        guard let screen = cozyScreen(containing: global) else { return }
        let local = CGPoint(x: global.x - screen.frame.minX, y: global.y - screen.frame.minY)
        worlds[screen.cozyDisplayID]?.frost.scrape(local)
    }

    private func setPrimary(down: Bool, option: Bool, global: CGPoint, clickCount: Int, now: TimeInterval) {
        if down && !primaryWasDown {
            if clickCount >= 2 || (lastClickTime > 0 && now - lastClickTime < 0.32) {
                if model.freezeOn {
                    model.freezeOn = false
                }
            }
            lastClickTime = now
        }
        primaryWasDown = down
        updateRoll(down: down, option: option, global: global)
    }

    private func updateRoll(down: Bool, option: Bool, global: CGPoint) {
        guard model.effectivelyEnabled, !fullscreenPaused else {
            rolling = nil
            return
        }
        if down && option {
            if rolling == nil {
                if pointerIsOverChrome(global) { return }
                guard let screen = cozyScreen(containing: global) else { return }
                rolling = RollingSnowball(screenID: screen.cozyDisplayID, startGlobal: global, pointGlobal: global)
            } else {
                rolling?.pointGlobal = global
                if let screen = cozyScreen(containing: global) {
                    rolling?.screenID = screen.cozyDisplayID
                }
            }
        } else if !down {
            finishRoll()
        } else if rolling != nil {
            rolling = nil
        }
    }

    private func finishRoll() {
        guard let roll = rolling else { return }
        rolling = nil
        let distance = hypot(roll.pointGlobal.x - roll.startGlobal.x, roll.pointGlobal.y - roll.startGlobal.y)
        guard distance > 8, let screen = cozyScreen(containing: roll.pointGlobal) else { return }
        let local = CGPoint(x: roll.pointGlobal.x - screen.frame.minX, y: roll.pointGlobal.y - screen.frame.minY)
        let radius = min(CGFloat(64), 10 + distance * 0.085)
        worlds[screen.cozyDisplayID]?.dropSnowball(at: local, radius: radius)
    }

    private func rollingDraw(for id: CGDirectDisplayID) -> RollingDraw? {
        guard let rolling = rolling, rolling.screenID == id, let screen = screen(for: id) else { return nil }
        let local = CGPoint(x: rolling.pointGlobal.x - screen.frame.minX, y: rolling.pointGlobal.y - screen.frame.minY)
        let distance = hypot(rolling.pointGlobal.x - rolling.startGlobal.x, rolling.pointGlobal.y - rolling.startGlobal.y)
        return RollingDraw(
            point: local,
            radius: min(CGFloat(64), 10 + distance * 0.085),
            rotation: distance * 0.02
        )
    }

    private func pointerIsOverChrome(_ point: CGPoint) -> Bool {
        if let window = popover?.contentViewController?.view.window, window.isVisible, window.frame.contains(point) {
            return true
        }
        if let frame = statusButtonFrame(), frame.contains(point) {
            return true
        }
        return false
    }

    private func statusButtonFrame() -> CGRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        let local = button.convert(button.bounds, to: nil)
        return window.convertToScreen(local)
    }
}

private struct RollingSnowball {
    var screenID: CGDirectDisplayID
    var startGlobal: CGPoint
    var pointGlobal: CGPoint
}

final class OverlayView: NSView {
    var displayID: CGDirectDisplayID = 0
    weak var controller: DesktopController?

    override var isOpaque: Bool { false }
    override var wantsUpdateLayer: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        controller?.draw(displayID: displayID, in: ctx, bounds: bounds)
    }
}
