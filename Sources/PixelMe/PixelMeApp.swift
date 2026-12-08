import AppKit
import PixelMeCore

@main
@MainActor
struct PixelMeApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let overlay = OverlayController(
        unit: UserDefaults.standard.string(forKey: "measurementUnit").flatMap(MeasurementUnit.init(rawValue:)) ?? .pixels
    )
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var shortcut = GlobalShortcut { [weak self] in self?.overlay.toggle() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay.unitDidChange = { UserDefaults.standard.set($0.rawValue, forKey: "measurementUnit") }
        shortcut.start()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.image = NSImage(systemSymbolName: "ruler", accessibilityDescription: "Pixel Me")
        statusItem.button?.toolTip = "Pixel Me"
        statusItem.button?.setAccessibilityLabel("Pixel Me")

        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        shortcut.stop()
        NotificationCenter.default.removeObserver(self)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let toggle = item(overlay.session.isActive ? "Finish Measuring" : "Start Measuring", #selector(toggleMeasurement))
        if shortcut.isRegistered {
            toggle.keyEquivalent = "m"
            toggle.keyEquivalentModifierMask = [.control, .shift]
        }
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(item("Measure Area", #selector(measureArea)))
        menu.addItem(item("Measure Distance", #selector(measureDistance)))
        menu.addItem(item("Show Crosshair", #selector(showCrosshair)))
        menu.addItem(.separator())

        let units = NSMenu(title: "Units")
        units.autoenablesItems = false
        let pixels = item("Pixels", #selector(usePixels))
        let points = item("Points", #selector(usePoints))
        pixels.state = overlay.unit == .pixels ? .on : .off
        points.state = overlay.unit == .points ? .on : .off
        units.addItem(pixels)
        units.addItem(points)
        let unitMenuItem = NSMenuItem(title: "Units", action: nil, keyEquivalent: "")
        unitMenuItem.submenu = units
        menu.addItem(unitMenuItem)

        let hasPins = !overlay.session.pins.isEmpty
        let copy = item("Copy Last Measurement", #selector(copyLatest))
        copy.isEnabled = hasPins
        let clear = item("Clear Pins", #selector(clearPins))
        clear.isEnabled = hasPins
        menu.addItem(copy)
        menu.addItem(clear)
        menu.addItem(.separator())
        menu.addItem(item("Quit Pixel Me", #selector(quit)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func toggleMeasurement() { overlay.toggle() }
    @objc private func measureArea() { overlay.begin(.area) }
    @objc private func measureDistance() { overlay.begin(.distance) }
    @objc private func showCrosshair() { overlay.begin(.crosshair) }
    @objc private func usePixels() { overlay.setUnit(.pixels) }
    @objc private func usePoints() { overlay.setUnit(.points) }
    @objc private func copyLatest() { overlay.copyLatest() }
    @objc private func clearPins() { overlay.clearPins() }
    @objc private func displaysChanged() { overlay.displaysChanged() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }
}
