import CoreGraphics
import Testing
@testable import PixelMeCore

struct MeasurementSessionTests {
    private let geometry = DisplayGeometry(size: CGSize(width: 100, height: 80), scale: 2)

    @Test func leavesPinsVisibleWhenMeasuringEnds() throws {
        var session = MeasurementSession()
        session.begin(.area)
        pinArea(in: &session, on: 1)
        session.escape()
        #expect(!session.isActive)
        #expect(session.preview(on: 1) == nil)
        let pin = try #require(session.pins.first)
        #expect(pin.displayID == 1)
        #expect(pin.measurement.readout(in: .pixels) == .area(width: 40, height: 20))
    }

    @Test func cancelsAnInProgressDragWithoutClosingTheOverlay() {
        var session = MeasurementSession()
        session.begin(.area)
        session.mouseDown(at: pointer(10, 10))
        session.move(to: pointer(40, 30))
        #expect(session.preview(on: 1) != nil)
        session.escape()
        session.mouseUp(at: pointer(40, 30))
        #expect(session.isActive)
        #expect(session.preview(on: 1) == nil)
        #expect(session.pins.isEmpty)
    }

    @Test func clampsToTheStartingDisplayAndKeepsPinsSeparate() throws {
        var session = MeasurementSession()
        session.begin(.area)
        session.mouseDown(at: pointer(85, 10))
        session.move(to: pointer(20, 20, displayID: 2))
        #expect(session.preview(on: 2) == nil)
        session.mouseUp(at: pointer(150, 20))
        let pin = try #require(session.pins.first)
        #expect(pin.displayID == 1)
        #expect(pin.measurement.readout(in: .pixels) == .area(width: 30, height: 20))
    }

    @Test func aReleaseOnASecondDisplayCancelsTheDrag() {
        var session = MeasurementSession()
        session.begin(.distance)
        session.mouseDown(at: pointer(90, 10))
        session.mouseUp(at: pointer(15, 10, displayID: 2))
        #expect(!session.isDragging)
        #expect(session.pins.isEmpty)
    }

    @Test func undoesAndRedoesPinsInOrder() {
        var session = MeasurementSession()
        session.begin(.area)
        pinArea(in: &session, on: 1)
        pinArea(in: &session, on: 2)
        session.undo()
        #expect(session.pins.map(\.displayID) == [1])
        session.redo()
        #expect(session.pins.map(\.displayID) == [1, 2])
    }

    @Test func addingAPinAfterUndoDiscardsTheRedoBranch() {
        var session = MeasurementSession()
        session.begin(.area)
        pinArea(in: &session, on: 1)
        session.undo()
        pinArea(in: &session, on: 2)
        session.redo()
        #expect(session.pins.map(\.displayID) == [2])
    }

    @Test func hidesTheCrosshairWhenThePointerLeavesItsDisplay() {
        var session = MeasurementSession()
        session.begin(.crosshair)
        session.move(to: pointer(10, 20))
        #expect(session.preview(on: 1)?.readout(in: .pixels) == .coordinates(x: 20, y: 40))
        session.leave(displayID: 1)
        #expect(session.preview(on: 1) == nil)
    }

    @Test func clearsPinnedAndUndoneMeasurements() {
        var session = MeasurementSession()
        session.begin(.area)
        pinArea(in: &session, on: 1)
        session.undo()
        session.clear()
        session.redo()
        #expect(session.pins.isEmpty)
    }

    private func pointer(_ x: CGFloat, _ y: CGFloat, displayID: DisplayID = 1) -> PointerLocation {
        PointerLocation(displayID: displayID, point: CGPoint(x: x, y: y), geometry: geometry)
    }

    private func pinArea(in session: inout MeasurementSession, on displayID: DisplayID) {
        session.mouseDown(at: pointer(10, 10, displayID: displayID))
        session.mouseUp(at: pointer(30, 20, displayID: displayID))
    }
}
