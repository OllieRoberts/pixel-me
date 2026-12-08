import AppKit
import Carbon
import PixelMeCore

struct OverlayDisplay {
    let id: DisplayID
    let frame: CGRect
    let scale: CGFloat
    let controlsTop: CGFloat

    var geometry: DisplayGeometry { DisplayGeometry(size: frame.size, scale: scale) }

    @MainActor
    static func connected() -> [Self] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let menuInset = screen.frame.maxY - screen.visibleFrame.maxY
            return Self(
                id: number.uint32Value, frame: screen.frame, scale: screen.backingScaleFactor,
                controlsTop: max(menuInset, screen.safeAreaInsets.top) + 14
            )
        }
    }
}

@MainActor
final class OverlayController {
    private let displays: @MainActor () -> [OverlayDisplay]
    private var showsControls = true
    private(set) var panels: [OverlayPanel] = []
    private(set) var session = MeasurementSession()
    private(set) var unit: MeasurementUnit
    var unitDidChange: ((MeasurementUnit) -> Void)?

    init(unit: MeasurementUnit = .pixels, displays: @escaping @MainActor () -> [OverlayDisplay] = OverlayDisplay.connected) {
        self.unit = unit
        self.displays = displays
    }

    func begin(_ tool: MeasurementTool) {
        if panels.isEmpty {
            panels = displays().map { OverlayPanel(display: $0, controller: self) }
        }
        guard let firstPanel = panels.first else { return }
        if !session.isActive { showsControls = true }
        session.begin(tool)

        let pointer = NSEvent.mouseLocation
        let hoveredPanel = panels.first { $0.frame.contains(pointer) }
        if let hoveredPanel {
            let pointInWindow = hoveredPanel.convertPoint(fromScreen: pointer)
            session.move(to: hoveredPanel.canvas.location(inWindow: pointInWindow))
        }
        refresh()
        let keyPanel = hoveredPanel ?? firstPanel
        keyPanel.makeKeyAndOrderFront(nil)
        keyPanel.makeFirstResponder(keyPanel.canvas)
    }

    func toggle() {
        if session.isActive {
            finish()
        } else {
            begin(session.tool)
        }
    }

    func finish() {
        session.end()
        refresh()
    }

    func displaysChanged() {
        session.end()
        session.clear()
        panels.forEach { $0.close() }
        panels.removeAll()
    }

    func setUnit(_ unit: MeasurementUnit) {
        guard self.unit != unit else { return }
        self.unit = unit
        unitDidChange?(unit)
        refresh()
    }

    func clearPins() {
        session.clear()
        refresh()
    }

    func copyLatest(to pasteboard: NSPasteboard = .general) {
        guard let pin = session.pins.last else { return }
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(pin.measurement.formatted(in: unit), forType: .string)
    }

    func move(to location: PointerLocation) {
        guard session.isDragging || session.tool == .crosshair else { return }
        session.move(to: location)
        refresh()
    }

    func leave(displayID: DisplayID) {
        session.leave(displayID: displayID)
        refresh()
    }

    func mouseDown(at location: PointerLocation) {
        session.mouseDown(at: location)
        refresh()
    }

    func mouseUp(at location: PointerLocation) {
        session.mouseUp(at: location)
        refresh()
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard session.isActive else { return false }
        if event.keyCode == UInt16(kVK_Escape) {
            session.escape()
            refresh()
            return true
        }

        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased()
        switch (modifiers, key) {
        case (.command, "z"):
            session.undo()
            refresh()
        case ([.command, .shift], "z"):
            session.redo()
            refresh()
        case (.command, "c"):
            copyLatest()
        case ([], "1"):
            begin(.area)
        case ([], "2"):
            begin(.distance)
        case ([], "3"):
            begin(.crosshair)
        case ([], "h"):
            if !event.isARepeat {
                showsControls.toggle()
                refresh()
            }
        default:
            return false
        }
        return true
    }

    private func refresh() {
        for panel in panels {
            let id = panel.displayID
            panel.present(
                active: session.isActive, showsControls: showsControls, tool: session.tool, unit: unit,
                pins: session.pins.filter { $0.displayID == id }.map(\.measurement),
                preview: session.preview(on: id)
            )
        }
    }
}
