import CoreGraphics
import Testing
@testable import PixelMeCore

struct WindowProbeGeometryTests {
    @Test func placesTheGuidesAtSourcePixelEdgesOnAnOffsetRetinaDisplay() throws {
        let raster = try fieldRaster(width: 40, height: 30)
        let geometry = WindowProbeGeometry(screenRect: CGRect(x: -420, y: 130, width: 20, height: 15), sourceScale: 2)
        let result = try #require(geometry.reading(
            at: CGPoint(x: -411.75, y: 136.1), in: raster, displayOrigin: CGPoint(x: -1440, y: 100)
        ))

        #expect(result.cursor == CGPoint(x: 1028.25, y: 36.25))
        let horizontal = try #require(result.horizontal)
        #expect(horizontal.start == CGPoint(x: 1023, y: 36.25))
        #expect(horizontal.end == CGPoint(x: 1034, y: 36.25))
        #expect(horizontal.pixels == 22)
        #expect(horizontal.points == 11)
        let vertical = try #require(result.vertical)
        #expect(vertical.start == CGPoint(x: 1028.25, y: 34))
        #expect(vertical.end == CGPoint(x: 1028.25, y: 40))
        #expect(vertical.pixels == 12)
        #expect(vertical.points == 6)
    }

    @Test func coversASingleBackingPixelOnAStandardDisplay() throws {
        let raster = try fieldRaster(width: 40, height: 30)
        let geometry = WindowProbeGeometry(screenRect: CGRect(x: 50, y: 70, width: 40, height: 30), sourceScale: 1)
        let result = try #require(geometry.reading(at: CGPoint(x: 57.2, y: 79.1), in: raster, displayOrigin: .zero))
        #expect(result.cursor == CGPoint(x: 57.5, y: 79.5))
        #expect(result.horizontal?.pixels == 22)
        #expect(result.horizontal?.points == 22)
        #expect(result.horizontal?.start.x == 56)
        #expect(result.horizontal?.end.x == 78)
    }

    @Test func givesNoReadingOutsideTheSharedWindow() throws {
        let raster = try fieldRaster(width: 40, height: 30)
        let geometry = WindowProbeGeometry(screenRect: CGRect(x: 50, y: 70, width: 40, height: 30), sourceScale: 1)
        #expect(geometry.reading(at: CGPoint(x: 49.9, y: 79.1), in: raster, displayOrigin: .zero) == nil)
        #expect(geometry.reading(at: CGPoint(x: 90, y: 79.1), in: raster, displayOrigin: .zero) == nil)
        #expect(geometry.reading(at: CGPoint(x: 55, y: CGFloat.infinity), in: raster, displayOrigin: .zero) == nil)
    }

    @Test func givesNoReadingForAResampledWindow() throws {
        let raster = try fieldRaster(width: 40, height: 30)
        let geometry = WindowProbeGeometry(screenRect: CGRect(x: 50, y: 70, width: 40, height: 30), sourceScale: 2)
        #expect(geometry.reading(at: CGPoint(x: 57.2, y: 79.1), in: raster, displayOrigin: .zero) == nil)
    }

    private func fieldRaster(width: Int, height: Int) throws -> PixelRaster {
        let samples: [UInt8] = (0..<(width * height)).flatMap { index in
            let inside = (6..<28).contains(index % width) && (8..<20).contains(index / width)
            let grey: UInt8 = inside ? 230 : 40
            return [grey, grey, grey, 255]
        }
        return try #require(PixelRaster(width: width, height: height, rgba: samples))
    }
}
