import AppKit
import Combine
import QuartzCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let model = AppModel()
    var controller: DesktopController!
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var timer: Timer?
    private var appliedFPS: Double = 0
    private var currentSymbol = ""
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller = DesktopController(model: model)
        model.attach(controller)
        controller.host = self
        buildStatusItem()
        buildPopover()
        controller.installMonitor()
        installObservers()
        model.loadThumbs()
        controller.layout()
        controller.configurationChanged(sceneDidChange: true)
        refreshCadence()
        model.refreshForecastIfNeeded()
        model.refreshTimeOfDay()
        model.validateLicenseIfNeeded()
        updateStatusItem()
        observeModel()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        controller.removeMonitor()
        controller.audio.stopAll()
    }

    func refreshCadence() {
        let fps = controller.currentPreferredFPS()
        if abs(fps - appliedFPS) < 0.01, timer != nil { return }
        appliedFPS = fps
        timer?.invalidate()
        let interval = 1.0 / fps
        let next = Timer(timeInterval: interval, target: self, selector: #selector(handleTick), userInfo: nil, repeats: true)
        next.tolerance = interval * 0.2
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    @objc func handleTick() {
        controller.tick(now: CACurrentMediaTime())
        model.expireBanner()
        refreshCadence()
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem?.button?.highlight(false)
    }

    @objc private func statusClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        let type = event?.type
        let controlClick = type == .leftMouseUp && event?.modifierFlags.contains(.control) == true
        if type == .rightMouseUp || controlClick {
            showMenu()
            return
        }
        togglePopover()
    }

    @objc private func openPopoverFromMenu() {
        togglePopover()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func screensChanged() {
        controller.layout()
        controller.runtimeChanged()
    }

    @objc private func powerChanged() {
        controller.runtimeChanged()
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        controller.statusItem = item
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(statusClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading
        button.toolTip = "CozyDesktop"
        updateStatusItem()
    }

    private func buildPopover() {
        let host = NSHostingController(rootView: ControlCenterView(model: model))
        host.view.frame = NSRect(x: 0, y: 0, width: 372, height: 640)
        popover.contentSize = NSSize(width: 372, height: 640)
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = host
        popover.delegate = self
        controller.popover = popover
    }

    private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            button.highlight(false)
            return
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.highlight(true)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open CozyDesktop", action: #selector(openPopoverFromMenu), keyEquivalent: "")
        open.target = self
        let quitItem = NSMenuItem(title: "Quit CozyDesktop", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        DispatchQueue.main.async { [weak self] in
            self?.statusItem?.menu = nil
        }
    }

    private func installObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(powerChanged),
            name: Notification.Name("NSProcessInfoPowerStateDidChange"),
            object: nil
        )
    }

    private func observeModel() {
        model.$scene
            .combineLatest(model.$temperatureText)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                self?.updateStatusItem()
            }
            .store(in: &cancellables)
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let symbol = model.scene.symbol
        if symbol != currentSymbol {
            currentSymbol = symbol
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: model.scene.title)
                ?? NSImage(systemSymbolName: "snowflake", accessibilityDescription: "CozyDesktop")
            if let image = image {
                image.isTemplate = true
                button.image = image
            }
        }
        if button.title != model.temperatureText {
            button.title = model.temperatureText
        }
    }
}
