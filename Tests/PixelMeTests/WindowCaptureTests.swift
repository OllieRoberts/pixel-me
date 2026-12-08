import CoreVideo
import Foundation
import PixelMeCore
import ScreenCaptureKit
import Testing
@testable import PixelMe

struct WindowCaptureTests {
    @Test func keepsDisplayFramesOnTheSelectedDisplayWithoutLocationMetadata() {
        let selected = CGRect(x: -1024, y: 300, width: 1024, height: 768)
        let scope = CaptureFrameScope.display(15, screenRect: selected, sourceScale: 2)

        #expect(scope.source == .display(15))
        #expect(scope.screenRect(reported: nil, sourceScale: 2) == selected)
        #expect(scope.screenRect(reported: .zero, sourceScale: 2) == selected)
        #expect(scope.screenRect(reported: selected, sourceScale: 2) == selected)
        #expect(scope.screenRect(reported: CGRect(origin: .zero, size: selected.size), sourceScale: 2) == selected)
        #expect(scope.screenRect(reported: selected.offsetBy(dx: 22, dy: 0), sourceScale: 2) == nil)
        #expect(scope.screenRect(reported: selected, sourceScale: 1) == nil)
    }

    @Test func aWindowStillUsesItsReportedLocation() {
        let location = CGRect(x: 20, y: 30, width: 62, height: 80)
        let scope = CaptureFrameScope.window(15)

        #expect(scope.source == .window(15))
        #expect(scope.screenRect(reported: nil, sourceScale: 1) == nil)
        #expect(scope.screenRect(reported: location, sourceScale: 2) == location)
    }

    @Test func convertsSurfacePointsToPixelsWithoutMovingTheWindow() throws {
        let screenRect = CGRect(x: -230, y: 134, width: 40, height: 24)
        let geometry = try #require(WindowFrameGeometry(
            screenRect: screenRect, contentRect: CGRect(x: 2, y: 4, width: 40, height: 24),
            sourceScale: 2, contentScale: 1, bufferWidth: 96, bufferHeight: 64
        ))

        #expect(geometry.screenRect == screenRect)
        #expect(geometry.pixelRect == CGRect(x: 4, y: 8, width: 80, height: 48))
    }

    @Test func rejectsResampledOrClippedContent() {
        let screenRect = CGRect(x: 50, y: 80, width: 40, height: 24)
        let contentRect = CGRect(x: 2, y: 4, width: 20, height: 12)

        #expect(WindowFrameGeometry(
            screenRect: screenRect, contentRect: contentRect, sourceScale: 2,
            contentScale: 0.5, bufferWidth: 96, bufferHeight: 64
        ) == nil)
        #expect(WindowFrameGeometry(
            screenRect: screenRect, contentRect: contentRect, sourceScale: 2,
            contentScale: 1, bufferWidth: 96, bufferHeight: 64
        ) == nil)
        #expect(WindowFrameGeometry(
            screenRect: screenRect, contentRect: CGRect(x: 2, y: 4, width: 40, height: 24),
            sourceScale: 2, contentScale: 1, bufferWidth: 80, bufferHeight: 48
        ) == nil)
    }

    @Test func copiesTheContentFromAFrameWithPadding() throws {
        var image: CVPixelBuffer?
        #expect(CVPixelBufferCreate(
            kCFAllocatorDefault, 9, 8, kCVPixelFormatType_32BGRA, nil, &image
        ) == kCVReturnSuccess)
        let pixelBuffer = try #require(image)
        try paintFixture(in: pixelBuffer)

        let geometry = try #require(WindowFrameGeometry(
            screenRect: CGRect(x: 100, y: 120, width: 6, height: 5),
            contentRect: CGRect(x: 1, y: 2, width: 6, height: 5),
            sourceScale: 1, contentScale: 1, bufferWidth: 9, bufferHeight: 8
        ))
        let raster = try #require(geometry.makeRaster(from: pixelBuffer))

        #expect(raster.width == 6)
        #expect(raster.height == 5)
        let probe = try #require(raster.probe(x: 2, y: 2))
        #expect(probe.horizontal == 1..<4)
        #expect(probe.vertical == 1..<4)
    }

    @Test func discardsPixelsAndRejectsLateFramesAfterStop() throws {
        let frames = WindowFrameBuffer()
        let raster = try #require(PixelRaster(width: 1, height: 1, rgba: [0, 0, 0, 255]))
        let firstFrame = CapturedWindowFrame(
            source: .window(4), screenRect: CGRect(x: 10, y: 20, width: 1, height: 1),
            raster: raster, sourceScale: 1
        )
        let movedFrame = CapturedWindowFrame(
            source: .window(4), screenRect: CGRect(x: 30, y: 40, width: 1, height: 1),
            raster: raster, sourceScale: 1
        )

        frames.replace(with: firstFrame)
        frames.replace(with: movedFrame)
        #expect(frames.latest?.screenRect.origin == CGPoint(x: 30, y: 40))

        frames.close()
        #expect(frames.latest == nil)
        frames.replace(with: firstFrame)
        #expect(frames.latest == nil)
    }

    @Test func closedBufferDoesNotReadLatePixels() {
        let frames = WindowFrameBuffer()
        frames.close()

        frames.replaceByConverting(screenRect: .zero, sourceScale: 1) {
            Issue.record("A late sample was allowed to read pixels after the buffer closed")
            return nil
        }

        #expect(frames.latest == nil)
    }

    @Test func keepsAValidFrameVisibleWhileItsReplacementIsConverted() throws {
        let frames = WindowFrameBuffer()
        let raster = try #require(PixelRaster(width: 1, height: 1, rgba: [30, 60, 90, 255]))
        let frame = CapturedWindowFrame(
            source: .window(4), screenRect: CGRect(x: 10, y: 20, width: 1, height: 1),
            raster: raster, sourceScale: 1
        )
        frames.replace(with: frame)

        frames.replaceByConverting(screenRect: frame.screenRect, sourceScale: frame.sourceScale) {
            #expect(frames.latest?.screenRect == frame.screenRect)
            return frame
        }

        #expect(frames.latest?.screenRect == frame.screenRect)

        frames.replaceByConverting(screenRect: frame.screenRect, sourceScale: frame.sourceScale) { nil }
        #expect(frames.latest == nil)
    }

    @Test func clearsThePreviousFrameBeforeConvertingChangedGeometry() throws {
        let frames = WindowFrameBuffer()
        let raster = try #require(PixelRaster(width: 1, height: 1, rgba: [30, 60, 90, 255]))
        let frame = CapturedWindowFrame(
            source: .window(4), screenRect: CGRect(x: 10, y: 20, width: 1, height: 1),
            raster: raster, sourceScale: 1
        )
        frames.replace(with: frame)

        let newRect = frame.screenRect.offsetBy(dx: 40, dy: -6)
        frames.replaceByConverting(screenRect: newRect, sourceScale: frame.sourceScale) {
            #expect(frames.latest == nil)
            return CapturedWindowFrame(source: .window(4), screenRect: newRect, raster: raster, sourceScale: 1)
        }

        #expect(frames.latest?.screenRect == newRect)
    }

    @available(macOS 15.2, *)
    @Test func retriesAnUnconfirmedStopOnceBeforeWaitingForAnotherRequest() {
        var stop = WindowStopRequest()
        let unknownError = NSError(domain: NSCocoaErrorDomain, code: 300)

        let firstRequest = stop.begin()
        let overlappingRequest = stop.begin()
        #expect(firstRequest)
        #expect(!overlappingRequest)
        #expect(stop.complete(error: unknownError) == .retry)

        let automaticRetry = stop.begin()
        #expect(automaticRetry)
        #expect(stop.complete(error: unknownError) == .wait)

        let manualRetry = stop.begin()
        #expect(manualRetry)
        let alreadyStopped = NSError(
            domain: SCStreamErrorDomain, code: SCStreamError.Code.attemptToStopStreamState.rawValue
        )
        #expect(stop.complete(error: alreadyStopped) == .finished)
    }

    private func paintFixture(in buffer: CVPixelBuffer) throws {
        #expect(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        let base = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<CVPixelBufferGetHeight(buffer) {
            for x in 0..<CVPixelBufferGetWidth(buffer) {
                let offset = y * stride + x * 4
                let value: UInt8 = (2..<5).contains(x) && (3..<6).contains(y) ? 30 : 240
                base[offset] = value
                base[offset + 1] = value
                base[offset + 2] = value
                base[offset + 3] = 255
            }
        }
    }
}
