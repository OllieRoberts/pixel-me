import Testing
@testable import PixelMeCore

struct PixelProbeTests {
    private struct Colour {
        let red: UInt8
        let green: UInt8
        let blue: UInt8

        init(_ grey: UInt8) {
            self.init(grey, grey, grey)
        }

        init(_ red: UInt8, _ green: UInt8, _ blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    @Test func findsBothInsideEdgesOfAOnePixelBorder() throws {
        let raster = try image(width: 14, height: 11) { x, y in
            let verticalBorder = (x == 2 || x == 11) && (2...8).contains(y)
            let horizontalBorder = (y == 2 || y == 8) && (2...11).contains(x)
            return Colour(verticalBorder || horizontalBorder ? 48 : 224)
        }
        let result = try #require(raster.probe(x: 7, y: 5))
        #expect(result.horizontal == 3..<11)
        #expect(result.vertical == 3..<8)
    }

    @Test func ignoresASpeckOnThePointerRow() throws {
        let raster = try image(width: 14, height: 11) { x, y in
            let inControl = (2..<12).contains(x) && (2..<9).contains(y)
            let speck = x == 6 && y == 5
            return Colour(inControl && !speck ? 232 : 39)
        }
        let result = try #require(raster.probe(x: 8, y: 5))
        #expect(result.horizontal == 2..<12)
        #expect(result.vertical == 2..<9)
    }

    @Test func measuresAOnePixelTallRegion() throws {
        let raster = try image(width: 12, height: 7) { x, y in
            Colour(y == 3 && (2..<9).contains(x) ? 226 : 38)
        }
        let result = try #require(raster.probe(x: 5, y: 3))
        #expect(result.horizontal == 2..<9)
        #expect(result.vertical == 3..<4)
    }

    @Test func requiresTwoEdgesOnEachMeasuredAxis() throws {
        let raster = try image(width: 12, height: 9) { x, y in
            Colour(x < 10 && (3..<7).contains(y) ? 226 : 38)
        }
        let result = try #require(raster.probe(x: 5, y: 4))
        #expect(result.horizontal == nil)
        #expect(result.vertical == 3..<7)
    }

    @Test func recognisesColourDifferencesAtSimilarBrightness() throws {
        let raster = try image(width: 10, height: 10) { x, y in
            let interior = (2..<7).contains(x) && (2..<7).contains(y)
            return interior ? Colour(190, 46, 70) : Colour(46, 89, 70)
        }
        let result = try #require(raster.probe(x: 4, y: 4))
        #expect(result.horizontal == 2..<7)
        #expect(result.vertical == 2..<7)
    }

    @Test func canResolveAnEdgeBelowTheDefaultContrastThreshold() throws {
        let raster = try image(width: 12, height: 9) { x, y in
            Colour((2..<10).contains(x) && (2..<7).contains(y) ? 217 : 203)
        }
        #expect(raster.probe(x: 6, y: 4) == nil)
        let result = try #require(raster.probe(x: 6, y: 4, contrastThreshold: 12))
        #expect(result.horizontal == 2..<10)
        #expect(result.vertical == 2..<7)
    }

    @Test func findsNoEdgesInAFlatImageOrBeyondTheImage() throws {
        let raster = try image(width: 10, height: 7) { _, _ in Colour(230) }
        #expect(raster.probe(x: 5, y: 3) == nil)
        #expect(raster.probe(x: 10, y: 3) == nil)
        #expect(raster.probe(x: 5, y: -1) == nil)
        #expect(raster.probe(x: 5, y: 3, contrastThreshold: 0) == nil)
    }

    @Test func rejectsInvalidRasterDimensionsAndStorage() {
        #expect(PixelRaster(width: 0, height: 1, rgba: []) == nil)
        #expect(PixelRaster(width: 2, height: 2, rgba: [0, 0, 0, 255]) == nil)
        #expect(PixelRaster(width: Int.max, height: 2, rgba: []) == nil)
    }

    private func image(width: Int, height: Int, colour: (Int, Int) -> Colour) throws -> PixelRaster {
        var pixels: [UInt8] = []
        for y in 0..<height {
            for x in 0..<width {
                let sample = colour(x, y)
                pixels.append(contentsOf: [sample.red, sample.green, sample.blue, 255])
            }
        }
        return try #require(PixelRaster(width: width, height: height, rgba: pixels))
    }
}
