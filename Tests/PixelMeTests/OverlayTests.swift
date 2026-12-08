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

    private func fixtureFrame() throws -> CGRect {
        _ = NSApplication.shared
        let visibleFrame = try #require(NSScreen.screens.first?.visibleFrame)
        return CGRect(x: visibleFrame.midX - 225, y: visibleFrame.midY - 140, width: 450, height: 280)
    }

    private func fixtureController(frame: CGRect) -> OverlayController {
        OverlayController(displays: { [OverlayDisplay(id: 1, frame: frame, scale: 2, controlsTop: 12)] })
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
