import AppKit
import PixelMeCore
import Testing
@testable import PixelMe

@MainActor
@Suite(.serialized)
struct OverlayTests {
    @Test func pinsADragAndHandsClicksBackToTheWindowUnderneath() async throws {
        let frame = try fixtureFrame()
        let underneath = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        underneath.isReleasedWhenClosed = false
        underneath.backgroundColor = .white
        underneath.level = .floating
        underneath.orderFrontRegardless()
        defer { underneath.close() }

        let controller = fixtureController(frame: frame)
        defer { controller.displaysChanged() }
        controller.begin(.area)
        let panel = try #require(controller.panels.first)
        panel.displayIfNeeded()
        underneath.displayIfNeeded()

        let hitPoint = panel.convertPoint(toScreen: panel.canvas.convert(CGPoint(x: 100, y: 150), to: nil))
        let measuringHit = try await hitWindow(at: hitPoint, waitingFor: panel.windowNumber)
        #expect(measuringHit == panel.windowNumber)
        #expect(panel.isKeyWindow)

        let down = try mouse(.leftMouseDown, at: CGPoint(x: 100, y: 150), in: panel)
        let drag = try mouse(.leftMouseDragged, at: CGPoint(x: 140, y: 175), in: panel)
        let up = try mouse(.leftMouseUp, at: CGPoint(x: 140, y: 175), in: panel)
        panel.canvas.mouseDown(with: down)
        panel.canvas.mouseDragged(with: drag)
        panel.canvas.mouseUp(with: up)
        #expect(controller.session.pins.first?.measurement.readout(in: .pixels) == .area(width: 80, height: 50))

        panel.sendEvent(try escape(in: panel))
        #expect(panel.isVisible)
        #expect(panel.ignoresMouseEvents)
        let finishedHit = try await hitWindow(at: hitPoint, waitingFor: underneath.windowNumber)
        #expect(finishedHit == underneath.windowNumber)
    }

    @Test func escapeBeforeTheFirstClickClosesTheOverlay() throws {
        let controller = fixtureController(frame: try fixtureFrame())
        defer { controller.displaysChanged() }
        controller.begin(.crosshair)
        let panel = try #require(controller.panels.first)
        #expect(panel.firstResponder === panel.canvas)
        panel.canvas.keyDown(with: try escape(in: panel))
        #expect(!controller.session.isActive)
        #expect(!panel.isVisible)
    }

    @Test func keepsTheControlsInsideTheDisplay() throws {
        let controller = fixtureController(frame: try fixtureFrame())
        defer { controller.displaysChanged() }
        controller.begin(.distance)
        let content = try #require(controller.panels.first?.contentView)
        content.layoutSubtreeIfNeeded()
        let controls = try #require(content.subviews.first { $0 is OverlayToolbar })
        #expect(content.bounds.contains(controls.frame))
        #expect(abs(content.bounds.maxY - controls.frame.maxY - 12) < 1)
    }

    @Test func makesTheAreaUnderTheControlsAvailableForMeasuring() throws {
        let controller = fixtureController(frame: try fixtureFrame())
        defer { controller.displaysChanged() }
        controller.begin(.area)
        let panel = try #require(controller.panels.first)
        let controls = try #require(panel.contentView?.subviews.first { $0 is OverlayToolbar })
        let hide = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "h", charactersIgnoringModifiers: "h", isARepeat: false, keyCode: 4
        ))

        #expect(controller.handleKey(hide))
        #expect(controls.isHidden)
        #expect(controller.session.isActive)

        #expect(controller.handleKey(hide))
        #expect(!controls.isHidden)
    }

    @Test func copiesTheLastPinInTheSelectedUnits() throws {
        let controller = fixtureController(frame: try fixtureFrame())
        defer { controller.displaysChanged() }
        let clipboard = NSPasteboard.withUniqueName()
        defer { clipboard.releaseGlobally() }

        controller.begin(.area)
        let canvas = try #require(controller.panels.first?.canvas)
        controller.mouseDown(at: canvas.location(inWindow: canvas.convert(CGPoint(x: 100, y: 120), to: nil)))
        controller.mouseUp(at: canvas.location(inWindow: canvas.convert(CGPoint(x: 140, y: 145), to: nil)))
        controller.setUnit(.points)
        controller.copyLatest(to: clipboard)
        #expect(clipboard.string(forType: .string) == "40 × 25 pt")
    }

    @Test func probesOnlyTheVisibleSharedWindowAndStopsFromTheShortcut() async throws {
        let frame = try fixtureFrame()
        let shared = fixtureWindow(frame)
        defer { shared.close() }

        let capture = FixtureWindowCapture()
        let controller = fixtureController(frame: frame, windowCapture: capture)
        defer { controller.displaysChanged() }
        controller.beginAutoMeasure()
        #expect(capture.state == .choosing)
        #expect(controller.panels.isEmpty)

        let pointer = CGPoint(x: frame.minX + 170, y: frame.maxY - 125)
        let desktopTop = try #require(NSScreen.screens.first?.frame.maxY)
        let width = Int(frame.width)
        let height = Int(frame.height)
        let pixels: [UInt8] = (0..<(width * height)).flatMap { index in
            let inside = (120..<290).contains(index % width) && (100..<155).contains(index / width)
            let grey: UInt8 = inside ? 220 : 45
            return [grey, grey, grey, 255]
        }
        let raster = try #require(PixelRaster(width: width, height: height, rgba: pixels))
        let sharedHit = try await hitWindow(at: pointer, waitingFor: shared.windowNumber)
        #expect(sharedHit == shared.windowNumber)
        capture.share(CapturedWindowFrame(
            source: .window(UInt32(shared.windowNumber)),
            screenRect: CGRect(x: frame.minX, y: desktopTop - frame.maxY, width: frame.width, height: frame.height),
            raster: raster, sourceScale: 1
        ))
        controller.updateAutoProbe(at: pointer)

        let panel = try #require(controller.panels.first)
        #expect(panel.isVisible)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.canvas.drawing.autoProbe?.formatted(in: .pixels) == "170 × 55 px")
        let liveHit = try await hitWindow(at: pointer, waitingFor: shared.windowNumber)
        #expect(liveHit == shared.windowNumber)

        let covering = fixtureWindow(frame)
        defer { covering.close() }
        let coveredHit = try await hitWindow(at: pointer, waitingFor: covering.windowNumber)
        #expect(coveredHit == covering.windowNumber)
        controller.updateAutoProbe(at: pointer)
        #expect(panel.canvas.drawing.autoProbe == nil)
        covering.orderOut(nil)

        let uncoveredHit = try await hitWindow(at: pointer, waitingFor: shared.windowNumber)
        #expect(uncoveredHit == shared.windowNumber)
        controller.updateAutoProbe(at: pointer)
        #expect(panel.canvas.drawing.autoProbe != nil)
        controller.toggleInstantAutoMeasure(at: pointer)
        #expect(capture.state == .idle)
        #expect(capture.latestFrame == nil)
        #expect(panel.canvas.drawing.autoProbe == nil)
        #expect(!panel.isVisible)
    }

    @Test func cancelsWindowSelectionWhenYouReturnToManualMeasurement() throws {
        let capture = FixtureWindowCapture()
        let controller = fixtureController(frame: try fixtureFrame(), windowCapture: capture)
        defer { controller.displaysChanged() }
        controller.beginAutoMeasure()
        #expect(capture.state == .choosing)
        controller.begin(.distance)
        #expect(capture.state == .idle)
        #expect(controller.session.isActive)
        #expect(controller.session.tool == .distance)
    }

    @Test func shortcutStartsInstantAutoMeasureOnTheDisplayUnderThePointer() throws {
        let capture = FixtureWindowCapture()
        let left = try fixtureFrame()
        let right = left.offsetBy(dx: left.width, dy: 0)
        let controller = OverlayController(displays: {
            [
                OverlayDisplay(id: 11, frame: left, scale: 2, controlsTop: 12),
                OverlayDisplay(id: 22, frame: right, scale: 2, controlsTop: 12),
            ]
        }, windowCapture: capture)
        defer { controller.displaysChanged() }
        controller.begin(.area)

        let pointer = CGPoint(x: right.midX, y: right.midY)
        controller.toggleInstantAutoMeasure(at: pointer)
        #expect(!controller.session.isActive)
        #expect(capture.instantDisplay == 22)
        #expect(capture.state == .starting)
        #expect(controller.panels.first { $0.displayID == 22 }?.canvas.drawing.startingInstant == true)
        #expect(controller.panels.first { $0.displayID == 11 }?.canvas.drawing.startingInstant == false)

        controller.toggleInstantAutoMeasure(at: pointer)
        #expect(capture.state == .idle)
        #expect(controller.panels.allSatisfy { !$0.isVisible })
    }

    @Test func screenPermissionRequirementLeavesWindowSelectionAvailable() throws {
        let capture = FixtureWindowCapture()
        let frame = try fixtureFrame()
        let controller = fixtureController(frame: frame, windowCapture: capture)
        defer { controller.displaysChanged() }

        controller.beginInstantAutoMeasure(at: CGPoint(x: frame.midX, y: frame.midY))
        capture.requireScreenPermission()
        #expect(!controller.autoMeasureIsRunning)
        #expect(controller.panels.allSatisfy { !$0.isVisible })

        controller.beginAutoMeasure()
        #expect(capture.state == .choosing)
    }

    @Test func instantAutoMeasureUsesDisplayIdentityRatherThanWindowIdentity() throws {
        let capture = FixtureWindowCapture()
        let frame = try fixtureFrame()
        let controller = fixtureController(frame: frame, windowCapture: capture)
        defer { controller.displaysChanged() }
        let pointer = CGPoint(x: frame.minX + 170, y: frame.maxY - 125)
        controller.beginInstantAutoMeasure(at: pointer)

        let desktopTop = try #require(NSScreen.screens.first?.frame.maxY)
        let width = Int(frame.width)
        let height = Int(frame.height)
        let pixels: [UInt8] = (0..<(width * height)).flatMap { index in
            let inside = (120..<290).contains(index % width) && (100..<155).contains(index / width)
            let grey: UInt8 = inside ? 220 : 45
            return [grey, grey, grey, 255]
        }
        let raster = try #require(PixelRaster(width: width, height: height, rgba: pixels))
        let screenRect = CGRect(x: frame.minX, y: desktopTop - frame.maxY, width: frame.width, height: frame.height)
        let panel = try #require(controller.panels.first)

        capture.share(CapturedWindowFrame(source: .display(2), screenRect: screenRect, raster: raster, sourceScale: 1))
        controller.updateAutoProbe(at: pointer)
        #expect(panel.canvas.drawing.autoProbe == nil)

        capture.share(CapturedWindowFrame(source: .display(1), screenRect: screenRect, raster: raster, sourceScale: 1))
        controller.updateAutoProbe(at: pointer)
        #expect(panel.canvas.drawing.autoProbe?.formatted(in: .pixels) == "170 × 55 px")
        #expect(panel.ignoresMouseEvents)
    }

    private func fixtureFrame() throws -> CGRect {
        _ = NSApplication.shared
        let visibleFrame = try #require(NSScreen.screens.first?.visibleFrame)
        return CGRect(x: visibleFrame.midX - 225, y: visibleFrame.midY - 140, width: 450, height: 280)
    }

    private func fixtureController(frame: CGRect, windowCapture: (any WindowCapturing)? = nil) -> OverlayController {
        OverlayController(
            displays: { [OverlayDisplay(id: 1, frame: frame, scale: 2, controlsTop: 12)] },
            windowCapture: windowCapture
        )
    }

    private func fixtureWindow(_ frame: CGRect) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .white
        window.level = .floating
        window.orderFrontRegardless()
        return window
    }

    private func hitWindow(at point: CGPoint, waitingFor expected: Int) async throws -> Int {
        // WindowServer applies ordering and hit-testing changes after the AppKit call returns.
        let deadline = ContinuousClock.now + .seconds(1)
        var hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        while hit != expected, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
            hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        }
        return hit
    }

    private func mouse(_ type: NSEvent.EventType, at point: CGPoint, in panel: OverlayPanel) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: panel.canvas.convert(point, to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    private func escape(in panel: OverlayPanel) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ))
    }
}

@MainActor
private final class FixtureWindowCapture: WindowCapturing {
    private(set) var state = WindowCaptureState.idle {
        didSet { stateDidChange?(state) }
    }
    private(set) var latestFrame: CapturedWindowFrame?
    private(set) var instantDisplay: UInt32?
    var stateDidChange: ((WindowCaptureState) -> Void)?

    func begin() { state = .choosing }

    func beginInstant(displayID: UInt32) {
        instantDisplay = displayID
        state = .starting
    }

    func requireScreenPermission() { state = .screenPermissionRequired }

    func share(_ frame: CapturedWindowFrame) {
        latestFrame = frame
        state = .sharing
    }

    func stop() {
        latestFrame = nil
        state = .idle
    }
}
