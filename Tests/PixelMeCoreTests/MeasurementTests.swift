import CoreGraphics
import Testing
@testable import PixelMeCore

struct MeasurementTests {
    private let retina = DisplayGeometry(size: CGSize(width: 100, height: 80), scale: 2)
    private let standard = DisplayGeometry(size: CGSize(width: 100, height: 80), scale: 1)

    @Test func measuresAnAreaDraggedUpAndLeft() throws {
        let measurement = try #require(ScreenMeasurement(
            tool: .area, from: CGPoint(x: 30, y: 40), to: CGPoint(x: 10, y: 15), on: retina
        ))
        #expect(measurement.shape == .area(CGRect(x: 10, y: 15, width: 20, height: 25)))
        #expect(measurement.readout(in: .pixels) == .area(width: 40, height: 50))
        #expect(measurement.readout(in: .points) == .area(width: 20, height: 25))
    }

    @Test func clampsASampleToTheEdgesOfItsOwnDisplay() throws {
        let measurement = try #require(ScreenMeasurement(
            tool: .area, from: CGPoint(x: 12, y: 50), to: CGPoint(x: -90, y: 230), on: standard
        ))
        #expect(measurement.shape == .area(CGRect(x: 0, y: 50, width: 12, height: 30)))
        #expect(measurement.readout(in: .pixels) == .area(width: 12, height: 30))
    }

    @Test func resolvesAOnePixelGapOnARetinaDisplay() throws {
        let measurement = try #require(ScreenMeasurement(
            tool: .distance, from: CGPoint(x: 10, y: 20), to: CGPoint(x: 10.5, y: 20), on: retina
        ))
        #expect(measurement.readout(in: .pixels) == .distance(1))
        #expect(measurement.readout(in: .points) == .distance(0.5))
    }

    @Test func projectsADistanceOntoItsDominantAxis() throws {
        let start = CGPoint(x: 18, y: 45)
        let measure = try #require(ScreenMeasurement(
            tool: .distance, from: start, to: CGPoint(x: 21, y: 10), on: retina
        ))
        #expect(measure.shape == .distance(from: start, to: CGPoint(x: 18, y: 10)))
        #expect(measure.readout(in: .pixels) == .distance(70))
    }

    @Test func snapsCrosshairToTheNearestBackingPixel() throws {
        let measurement = try #require(ScreenMeasurement(
            tool: .crosshair, from: .zero, to: CGPoint(x: 2.3, y: 7.1), on: retina
        ))
        #expect(measurement.shape == .crosshair(CGPoint(x: 2.5, y: 7)))
        #expect(measurement.readout(in: .pixels) == .coordinates(x: 5, y: 14))
    }

    @Test func ignoresZeroSizeSelections() {
        let start = CGPoint(x: 20, y: 20)
        #expect(ScreenMeasurement(tool: .distance, from: start, to: start, on: standard) == nil)
        #expect(ScreenMeasurement(tool: .area, from: start, to: CGPoint(x: 25, y: 20), on: standard) == nil)
    }
}
