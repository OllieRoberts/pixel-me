import AppKit
import PixelMeCore

@MainActor
final class OverlayPanel: NSPanel {
    let displayID: DisplayID
    let canvas: OverlayCanvas
    private let controls: OverlayToolbar

    override var canBecomeKey: Bool { !ignoresMouseEvents }
    override var canBecomeMain: Bool { false }

    init(display: OverlayDisplay, controller: OverlayController) {
        displayID = display.id
        canvas = OverlayCanvas(display: display, controller: controller)
        controls = OverlayToolbar(controller: controller)
        super.init(contentRect: display.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)

        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isRestorable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .ignoresCycle]
        setFrame(display.frame, display: false)

        let root = NSView(frame: CGRect(origin: .zero, size: display.frame.size))
        canvas.frame = root.bounds
        canvas.autoresizingMask = [.width, .height]
        root.addSubview(canvas)
        controls.translatesAutoresizingMaskIntoConstraints = false
        controls.isHidden = true
        root.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            controls.topAnchor.constraint(equalTo: root.topAnchor, constant: display.controlsTop),
        ])
        contentView = root
    }

    func present(
        active: Bool, showsControls: Bool, tool: MeasurementTool, unit: MeasurementUnit,
        pins: [ScreenMeasurement], preview: ScreenMeasurement?, autoProbe: WindowProbeReading?,
        startingInstant: Bool
    ) {
        let wasActive = canvas.drawing.active
        if wasActive && !active { orderOut(nil) }
        ignoresMouseEvents = !active
        controls.isHidden = !active || !showsControls
        controls.update(tool: tool, unit: unit)
        canvas.drawing = .init(
            active: active, unit: unit, pins: pins, preview: preview, autoProbe: autoProbe, startingInstant: startingInstant
        )

        if active || !pins.isEmpty || autoProbe != nil || startingInstant {
            if !isVisible { orderFrontRegardless() }
        } else if isVisible {
            orderOut(nil)
        }
    }
}

@MainActor
final class OverlayToolbar: NSView {
    private weak var controller: OverlayController?
    private let tools = NSSegmentedControl(
        labels: MeasurementTool.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil
    )
    private let units = NSButton(title: "px", target: nil, action: nil)
    private let hint = NSTextField(labelWithString: "")

    init(controller: OverlayController) {
        self.controller = controller
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.backgroundColor = OverlayStyle.surface.cgColor
        layer?.cornerRadius = 15
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let done = NSButton(title: "Done", target: self, action: #selector(finish))
        done.toolTip = "Finish measuring (Esc)"
        done.bezelStyle = .rounded
        done.controlSize = .small
        tools.target = self
        tools.action = #selector(changeTool)
        tools.segmentStyle = .rounded
        tools.controlSize = .small
        tools.setAccessibilityLabel("Measurement tool")
        units.target = self
        units.action = #selector(changeUnit)
        units.bezelStyle = .rounded
        units.controlSize = .small
        units.toolTip = "Switch between pixels and points"
        units.setAccessibilityLabel("Switch measurement units")
        units.widthAnchor.constraint(equalToConstant: 36).isActive = true

        let row = NSStackView(views: [tools, units, done])
        row.spacing = 8
        hint.alignment = .center
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = NSColor.white.withAlphaComponent(0.85)
        let layout = NSStackView(views: [row, hint])
        layout.orientation = .vertical
        layout.alignment = .centerX
        layout.spacing = 7
        layout.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 9, right: 12)
        layout.translatesAutoresizingMaskIntoConstraints = false
        addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: leadingAnchor),
            layout.trailingAnchor.constraint(equalTo: trailingAnchor),
            layout.topAnchor.constraint(equalTo: topAnchor),
            layout.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func update(tool: MeasurementTool, unit: MeasurementUnit) {
        if tools.selectedSegment != tool.rawValue { tools.selectedSegment = tool.rawValue }
        if units.title != unit.symbol { units.title = unit.symbol }
        let instruction = "\(tool.hint)  ·  H hides tools"
        if hint.stringValue != instruction { hint.stringValue = instruction }
    }

    @objc private func changeTool() {
        if let tool = MeasurementTool(rawValue: tools.selectedSegment) { controller?.begin(tool) }
    }

    @objc private func changeUnit() {
        guard let controller else { return }
        controller.setUnit(controller.unit == .pixels ? .points : .pixels)
        window?.makeFirstResponder((window as? OverlayPanel)?.canvas)
    }

    @objc private func finish() { controller?.finish() }
}
