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
    private struct AutoProbe: Equatable {
        let displayID: DisplayID
        let reading: WindowProbeReading
    }

    private let displays: @MainActor () -> [OverlayDisplay]
    private let windowCapture: (any WindowCapturing)?
    private var showsControls = true
    private var startingInstantOn: DisplayID?
    private var autoUpdates: Task<Void, Never>?
    private var autoProbe: AutoProbe? {
        didSet {
            if autoProbe != oldValue { refresh() }
        }
    }
    private(set) var panels: [OverlayPanel] = []
    private(set) var session = MeasurementSession()
    private(set) var unit: MeasurementUnit
    var unitDidChange: ((MeasurementUnit) -> Void)?

    var supportsAutoMeasure: Bool { windowCapture != nil }
    var autoMeasureState: WindowCaptureState { windowCapture?.state ?? .idle }
    var autoMeasureIsRunning: Bool {
        switch autoMeasureState {
        case .choosing, .starting, .sharing, .stopping:
            return true
        case .idle, .failed, .screenPermissionRequired:
            return false
        }
    }

    init(
        unit: MeasurementUnit = .pixels,
        displays: @escaping @MainActor () -> [OverlayDisplay] = OverlayDisplay.connected,
        windowCapture: (any WindowCapturing)? = nil
    ) {
        self.unit = unit
        self.displays = displays
        self.windowCapture = windowCapture
        windowCapture?.stateDidChange = { [weak self] state in self?.sharingStateDidChange(state) }
    }

    func begin(_ tool: MeasurementTool) {
        stopAutoMeasure()
        preparePanels()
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
        if session.isActive || autoMeasureIsRunning {
            finish()
        } else {
            begin(session.tool)
        }
    }

    func beginAutoMeasure() {
        guard let windowCapture, !autoMeasureIsRunning else { return }
        session.end()
        refresh()
        windowCapture.begin()
    }

    func toggleInstantAutoMeasure(at pointer: CGPoint = NSEvent.mouseLocation) {
        if autoMeasureIsRunning {
            finish()
        } else {
            beginInstantAutoMeasure(at: pointer)
        }
    }

    func beginInstantAutoMeasure(at pointer: CGPoint = NSEvent.mouseLocation) {
        guard let windowCapture, !autoMeasureIsRunning,
              let display = displays().first(where: { $0.frame.contains(pointer) }) else { return }
        session.end()
        preparePanels()
        startingInstantOn = display.id
        refresh()
        windowCapture.beginInstant(displayID: display.id)
        if autoMeasureState != .starting {
            startingInstantOn = nil
            refresh()
        }
    }

    func finish() {
        session.end()
        stopAutoMeasure()
        refresh()
    }

    func displaysChanged() {
        stopAutoMeasure()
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

    func updateAutoProbe(at pointer: CGPoint) {
        guard autoMeasureState == .sharing, let frame = windowCapture?.latestFrame,
              let panel = panels.first(where: { $0.frame.contains(pointer) }),
              let desktopTop = NSScreen.screens.first?.frame.maxY else {
            autoProbe = nil
            return
        }

        let screenPoint = CGPoint(x: pointer.x, y: desktopTop - pointer.y)
        guard frame.screenRect.contains(screenPoint) else {
            autoProbe = nil
            return
        }
        switch frame.source {
        case .window(let windowID):
            guard NSWindow.windowNumber(at: pointer, belowWindowWithWindowNumber: 0) == Int(windowID) else {
                autoProbe = nil
                return
            }
        case .display(let displayID):
            guard panel.displayID == displayID else {
                autoProbe = nil
                return
            }
        }

        let origin = CGPoint(x: panel.frame.minX, y: desktopTop - panel.frame.maxY)
        let geometry = WindowProbeGeometry(screenRect: frame.screenRect, sourceScale: frame.sourceScale)
        let reading = geometry.reading(at: screenPoint, in: frame.raster, displayOrigin: origin)
        autoProbe = reading.map { AutoProbe(displayID: panel.displayID, reading: $0) }
    }

    private func preparePanels() {
        if panels.isEmpty {
            panels = displays().map { OverlayPanel(display: $0, controller: self) }
        }
    }

    private func sharingStateDidChange(_ state: WindowCaptureState) {
        if state != .starting { startingInstantOn = nil }
        clearAutoProbe()
        refresh()
        guard state == .sharing else { return }
        preparePanels()
        guard !panels.isEmpty else {
            windowCapture?.stop()
            return
        }
        // Poll the pointer so the live guide stays click-through and never takes keyboard focus.
        autoUpdates = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.updateAutoProbe(at: NSEvent.mouseLocation)
                do {
                    try await Task.sleep(for: .milliseconds(33))
                } catch {
                    return
                }
            }
        }
    }

    private func stopAutoMeasure() {
        startingInstantOn = nil
        clearAutoProbe()
        if autoMeasureIsRunning { windowCapture?.stop() }
    }

    private func clearAutoProbe() {
        autoUpdates?.cancel()
        autoUpdates = nil
        autoProbe = nil
    }

    private func refresh() {
        for panel in panels {
            let id = panel.displayID
            panel.present(
                active: session.isActive, showsControls: showsControls, tool: session.tool, unit: unit,
                pins: session.pins.filter { $0.displayID == id }.map(\.measurement),
                preview: session.preview(on: id),
                autoProbe: autoProbe?.displayID == id ? autoProbe?.reading : nil,
                startingInstant: startingInstantOn == id
            )
        }
    }
}
