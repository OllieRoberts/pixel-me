import AppKit
import PixelMeCore

extension MeasurementTool {
    var title: String {
        switch self {
        case .area: "Area"
        case .distance: "Distance"
        case .crosshair: "Crosshair"
        }
    }

    var hint: String {
        switch self {
        case .area: "Drag across an area to pin its size"
        case .distance: "Drag from one edge to another to pin the gap"
        case .crosshair: "Move to check alignment. Click to pin the guides."
        }
    }
}

extension MeasurementUnit {
    var symbol: String { self == .pixels ? "px" : "pt" }

    func number(_ value: CGFloat) -> String {
        Double(value).formatted(.number.grouping(.never).precision(.fractionLength(0 ... 2)))
    }
}

extension ScreenMeasurement {
    func formatted(in unit: MeasurementUnit) -> String {
        switch readout(in: unit) {
        case .area(let width, let height):
            return "\(unit.number(width)) × \(unit.number(height)) \(unit.symbol)"
        case .distance(let length):
            return "\(unit.number(length)) \(unit.symbol)"
        case .coordinates(let x, let y):
            return "x \(unit.number(x))   y \(unit.number(y)) \(unit.symbol)"
        }
    }
}

extension WindowProbeReading {
    func formatted(in unit: MeasurementUnit) -> String {
        func length(_ span: Span) -> String {
            unit.number(unit == .pixels ? CGFloat(span.pixels) : span.points)
        }
        switch (horizontal, vertical) {
        case (.some(let width), .some(let height)):
            return "\(length(width)) × \(length(height)) \(unit.symbol)"
        case (.some(let width), nil):
            return "Width \(length(width)) \(unit.symbol)"
        case (nil, .some(let height)):
            return "Height \(length(height)) \(unit.symbol)"
        case (nil, nil):
            return ""
        }
    }
}

@MainActor
enum OverlayStyle {
    static let surface = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.14, alpha: 1)
    static let area = NSColor(srgbRed: 0.38, green: 0.95, blue: 0.76, alpha: 1)
    static let distance = NSColor(srgbRed: 1, green: 0.78, blue: 0.42, alpha: 1)
    static let crosshair = NSColor(srgbRed: 0.70, green: 0.79, blue: 1, alpha: 1)
}

@MainActor
final class OverlayCanvas: NSView {
    struct Drawing: Equatable {
        var active = false
        var unit = MeasurementUnit.pixels
        var pins: [ScreenMeasurement] = []
        var preview: ScreenMeasurement?
        var autoProbe: WindowProbeReading?
        var startingInstant = false
    }

    private let display: OverlayDisplay
    private weak var controller: OverlayController?
    private var pointerTracking: NSTrackingArea?
    var drawing = Drawing() {
        didSet {
            if oldValue.active != drawing.active {
                updateTrackingAreas()
                window?.invalidateCursorRects(for: self)
            }
            if oldValue != drawing { needsDisplay = true }
        }
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { true }

    init(display: OverlayDisplay, controller: OverlayController) {
        self.display = display
        self.controller = controller
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        pointerTracking = nil
        guard drawing.active else { return }
        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        pointerTracking = trackingArea
    }

    override func resetCursorRects() {
        if drawing.active { addCursorRect(bounds, cursor: .crosshair) }
    }

    func location(inWindow point: CGPoint) -> PointerLocation {
        PointerLocation(displayID: display.id, point: convert(point, from: nil), geometry: display.geometry)
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { controller?.leave(displayID: display.id) }
    override func mouseMoved(with event: NSEvent) { controller?.move(to: location(inWindow: event.locationInWindow)) }
    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        controller?.mouseDown(at: location(inWindow: event.locationInWindow))
    }

    override func mouseUp(with event: NSEvent) {
        controller?.mouseUp(at: location(inWindow: event.locationInWindow))
    }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true { super.keyDown(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        if drawing.active {
            NSColor.black.withAlphaComponent(0.05).setFill()
            dirtyRect.fill()
        }
        for pin in drawing.pins { draw(pin, live: false) }
        if let preview = drawing.preview { draw(preview, live: true) }
        if let autoProbe = drawing.autoProbe { draw(autoProbe) }
        if drawing.startingInstant {
            drawBadge("Starting Auto Measure…",
                      near: CGPoint(x: bounds.midX - 88, y: display.controlsTop), accent: OverlayStyle.crosshair)
        }
    }

    private func draw(_ measurement: ScreenMeasurement, live: Bool) {
        let path: NSBezierPath
        let labelPosition: CGPoint
        let accent: NSColor

        switch measurement.shape {
        case .area(let rect):
            accent = OverlayStyle.area
            path = NSBezierPath(rect: rect)
            accent.withAlphaComponent(live ? 0.11 : 0.045).setFill()
            path.fill()
            labelPosition = CGPoint(x: rect.midX, y: rect.maxY)
        case .distance(let start, let end):
            accent = OverlayStyle.distance
            path = NSBezierPath()
            addRuler(to: path, from: start, to: end)
            labelPosition = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        case .crosshair(let point):
            accent = OverlayStyle.crosshair
            path = NSBezierPath()
            addLine(to: path, from: CGPoint(x: 0, y: point.y), to: CGPoint(x: bounds.maxX, y: point.y))
            addLine(to: path, from: CGPoint(x: point.x, y: 0), to: CGPoint(x: point.x, y: bounds.maxY))
            path.setLineDash([5, 4], count: 2, phase: 0)
            labelPosition = point
        }

        drawGuide(path, accent: accent, width: live ? 1.5 : 1)
        drawBadge(measurement.formatted(in: drawing.unit), near: labelPosition, accent: accent)
    }

    private func draw(_ reading: WindowProbeReading) {
        let path = NSBezierPath()
        if let span = reading.horizontal { addRuler(to: path, from: span.start, to: span.end) }
        if let span = reading.vertical { addRuler(to: path, from: span.start, to: span.end) }
        drawGuide(path, accent: OverlayStyle.crosshair, width: 1.5)
        drawBadge(reading.formatted(in: drawing.unit), near: reading.cursor, accent: OverlayStyle.crosshair)
    }

    private func drawGuide(_ path: NSBezierPath, accent: NSColor, width: CGFloat) {
        path.lineWidth = 3
        OverlayStyle.surface.withAlphaComponent(0.8).setStroke()
        path.stroke()
        path.lineWidth = width
        accent.setStroke()
        path.stroke()
    }

    private func addRuler(to path: NSBezierPath, from start: CGPoint, to end: CGPoint) {
        addLine(to: path, from: start, to: end)
        let horizontal = start.y == end.y
        let dx: CGFloat = horizontal ? 0 : 5
        let dy: CGFloat = horizontal ? 5 : 0
        for point in [start, end] {
            addLine(to: path, from: CGPoint(x: point.x - dx, y: point.y - dy),
                    to: CGPoint(x: point.x + dx, y: point.y + dy))
        }
    }

    private func addLine(to path: NSBezierPath, from start: CGPoint, to end: CGPoint) {
        path.move(to: start)
        path.line(to: end)
    }

    private func drawBadge(_ text: String, near point: CGPoint, accent: NSColor) {
        let label = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: accent,
        ])
        let size = label.size()
        let width = ceil(size.width) + 18
        let height = ceil(size.height) + 8
        let x = max(6, min(point.x + 10, bounds.maxX - width - 6))
        let y = max(6, min(point.y + 10, bounds.maxY - height - 6))
        let badge = NSBezierPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), xRadius: 6, yRadius: 6)
        OverlayStyle.surface.setFill()
        badge.fill()
        accent.withAlphaComponent(0.68).setStroke()
        badge.stroke()
        label.draw(at: CGPoint(x: x + 9, y: y + 4))
    }
}
