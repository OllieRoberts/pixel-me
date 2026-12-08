import Accelerate
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import PixelMeCore
@preconcurrency import ScreenCaptureKit

enum WindowCaptureState: Equatable {
    case idle, choosing, starting, sharing, stopping, screenPermissionRequired, failed
}

enum CaptureSource: Equatable, Sendable {
    case window(UInt32)
    case display(UInt32)
}

struct CapturedWindowFrame: Sendable {
    let source: CaptureSource
    let screenRect: CGRect
    let raster: PixelRaster
    let sourceScale: CGFloat
}

@MainActor
protocol WindowCapturing: AnyObject {
    var state: WindowCaptureState { get }
    var stateDidChange: ((WindowCaptureState) -> Void)? { get set }
    var latestFrame: CapturedWindowFrame? { get }
    func begin()
    func beginInstant(displayID: UInt32)
    func stop()
}

@available(macOS 15.2, *)
@MainActor
final class WindowCapture: WindowCapturing {
    private(set) var state: WindowCaptureState = .idle {
        didSet {
            if oldValue != state { stateDidChange?(state) }
        }
    }

    var stateDidChange: ((WindowCaptureState) -> Void)?
    var latestFrame: CapturedWindowFrame? {
        state == .sharing ? callbacks?.frames.latest : nil
    }

    private lazy var picker = SCContentSharingPicker.shared
    private let sampleQueue = DispatchQueue(label: "io.github.ollieroberts.pixel-me.window-frames")
    private var callbacks: WindowCaptureCallbacks?
    private var displayDiscovery: Task<Void, Never>?
    private var stream: SCStream?
    private var output: WindowFrameOutput?
    private var isStarting = false
    private var stoppedDuringStart = false
    private var stopRequest = WindowStopRequest()
    private var resultAfterStop: WindowCaptureState = .idle
    private var configuredSize: WindowPixelSize?
    private var requestedSize: WindowPixelSize?
    private var isResizing = false

    func begin() {
        guard callbacks == nil else { return }
        let observer = WindowCaptureCallbacks(owner: self, usesPicker: true)
        callbacks = observer

        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = [.singleWindow]
        configuration.allowsChangingSelectedContent = false
        if let bundleID = Bundle.main.bundleIdentifier {
            configuration.excludedBundleIDs = [bundleID]
        }
        picker.defaultConfiguration = configuration
        picker.maximumStreamCount = 1
        picker.add(observer)
        picker.isActive = true
        state = .choosing
        if callbacks === observer { picker.present(using: .window) }
    }

    func beginInstant(displayID: UInt32) {
        guard callbacks == nil else { return }
        guard displayID != 0 else {
            state = .failed
            return
        }

        let observer = WindowCaptureCallbacks(owner: self, usesPicker: false)
        callbacks = observer
        state = .starting
        guard callbacks === observer else { return }

        // Only this explicit action can request the app-wide permission.
        let mayCapture = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        guard callbacks === observer else { return }
        guard mayCapture else {
            finish(observer, result: .screenPermissionRequired)
            return
        }

        displayDiscovery = Task { [weak self] in
            await self?.discoverDisplay(displayID, for: observer)
        }
    }

    func stop() {
        guard let callbacks else {
            state = .idle
            return
        }
        if state == .stopping {
            requestStreamStop(callbacks)
        } else {
            stop(callbacks, result: .idle)
        }
    }

    fileprivate func selectionMade(_ filter: SCContentFilter, for observer: WindowCaptureCallbacks) {
        guard callbacks === observer, observer.usesPicker, state == .choosing, observer.frames.isOpen else { return }
        guard filter.style == .window, filter.includedWindows.count == 1,
              let window = filter.includedWindows.first, window.windowID != 0,
              let size = WindowPixelSize(screenRect: filter.contentRect, scale: CGFloat(filter.pointPixelScale))
        else {
            finish(observer, result: .failed)
            return
        }

        startStream(filter, scope: .window(window.windowID), size: size, observer: observer)
    }

    private func discoverDisplay(_ displayID: UInt32, for observer: WindowCaptureCallbacks) async {
        guard callbacks === observer, !Task.isCancelled else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard callbacks === observer, !Task.isCancelled else { return }
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                finish(observer, result: .failed)
                return
            }

            var excludedApp = ownApplication(in: content)
            if excludedApp == nil {
                let currentProcess = try await SCShareableContent.currentProcess
                guard callbacks === observer, !Task.isCancelled else { return }
                excludedApp = ownApplication(in: currentProcess)
            }
            guard let excludedApp else {
                finish(observer, result: .failed)
                return
            }

            let filter = SCContentFilter(display: display, excludingApplications: [excludedApp], exceptingWindows: [])
            let scale = CGFloat(filter.pointPixelScale)
            guard let size = WindowPixelSize(screenRect: display.frame, scale: scale) else {
                finish(observer, result: .failed)
                return
            }

            displayDiscovery = nil
            let scope = CaptureFrameScope.display(displayID, screenRect: display.frame, sourceScale: scale)
            startStream(filter, scope: scope, size: size, observer: observer)
        } catch {
            finish(observer, result: failureState(for: error, observer: observer))
        }
    }

    private func ownApplication(in content: SCShareableContent) -> SCRunningApplication? {
        let pid = ProcessInfo.processInfo.processIdentifier
        return content.applications.first { $0.processID == pid }
            ?? content.windows.lazy.compactMap(\.owningApplication).first { $0.processID == pid }
    }

    private func startStream(
        _ filter: SCContentFilter, scope: CaptureFrameScope, size: WindowPixelSize, observer: WindowCaptureCallbacks
    ) {
        guard callbacks === observer, stream == nil, observer.frames.isOpen else { return }
        let output = WindowFrameOutput(scope: scope, observer: observer)
        let selectedStream = SCStream(filter: filter, configuration: configuration(for: size), delegate: observer)
        if observer.usesPicker { picker.setConfiguration(picker.defaultConfiguration, for: selectedStream) }

        do {
            try selectedStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
        } catch {
            finish(observer, result: failureState(for: error, observer: observer))
            return
        }

        self.output = output
        stream = selectedStream
        configuredSize = size
        isStarting = true
        selectedStream.startCapture { [weak self] error in
            Task { @MainActor [weak self] in self?.startFinished(observer, error: error) }
        }
        state = .starting
    }

    fileprivate func stop(_ observer: WindowCaptureCallbacks, result: WindowCaptureState) {
        guard callbacks === observer, state != .stopping else { return }
        discardFrames(observer)
        guard stream != nil else {
            finish(observer, result: result)
            return
        }

        resultAfterStop = result
        state = .stopping
        // A stop sent before start completes can fail while the stream is still starting.
        requestStreamStop(observer)
    }

    fileprivate func streamStopped(_ observer: WindowCaptureCallbacks, result: WindowCaptureState) {
        guard callbacks === observer else { return }
        if isStarting {
            stoppedDuringStart = true
            stop(observer, result: result)
        } else {
            finish(observer, result: state == .stopping ? resultAfterStop : result)
        }
    }

    fileprivate func resize(to size: WindowPixelSize, observer: WindowCaptureCallbacks) {
        guard callbacks === observer, state == .starting || state == .sharing else { return }
        requestedSize = size
        updateStreamSize(observer)
    }

    private func startFinished(_ observer: WindowCaptureCallbacks, error: (any Error)?) {
        guard callbacks === observer else { return }
        isStarting = false
        if stoppedDuringStart {
            finish(observer, result: resultAfterStop)
        } else if state == .stopping {
            requestStreamStop(observer)
        } else if let error {
            stop(observer, result: failureState(for: error, observer: observer))
        } else {
            guard observer.frames.isOpen else { return }
            state = .sharing
            updateStreamSize(observer)
        }
    }

    private func failureState(for error: any Error, observer: WindowCaptureCallbacks) -> WindowCaptureState {
        if !observer.usesPicker, (error as? SCStreamError)?.code == .userDeclined {
            return .screenPermissionRequired
        }
        return .failed
    }

    private func requestStreamStop(_ observer: WindowCaptureCallbacks) {
        guard callbacks === observer, state == .stopping, !isStarting, let stream, stopRequest.begin() else { return }
        stream.stopCapture { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self, self.callbacks === observer else { return }
                switch self.stopRequest.complete(error: error) {
                case .finished:
                    self.finish(observer, result: self.resultAfterStop)
                case .retry:
                    self.requestStreamStop(observer)
                case .wait:
                    // Keep the same stream sealed until an explicit retry or system stop.
                    break
                }
            }
        }
    }

    private func discardFrames(_ observer: WindowCaptureCallbacks) {
        observer.frames.close()
        if let output {
            try? stream?.removeStreamOutput(output, type: .screen)
            self.output = nil
        }
    }

    private func finish(_ observer: WindowCaptureCallbacks, result: WindowCaptureState) {
        guard callbacks === observer else { return }
        discardFrames(observer)
        stream = nil
        callbacks = nil
        displayDiscovery?.cancel()
        displayDiscovery = nil
        isStarting = false
        stoppedDuringStart = false
        stopRequest = WindowStopRequest()
        isResizing = false
        configuredSize = nil
        requestedSize = nil
        if observer.usesPicker {
            picker.isActive = false
            picker.remove(observer)
        }
        state = result
    }

    private func updateStreamSize(_ observer: WindowCaptureCallbacks) {
        guard state == .sharing, !isResizing, let stream, let requestedSize,
              requestedSize != configuredSize else { return }
        isResizing = true
        configuredSize = requestedSize
        stream.updateConfiguration(configuration(for: requestedSize)) { [weak self] error in
            let updated = error == nil
            Task { @MainActor [weak self] in
                guard let self, self.callbacks === observer, self.state == .sharing else { return }
                self.isResizing = false
                if updated {
                    self.updateStreamSize(observer)
                } else {
                    self.stop(observer, result: .failed)
                }
            }
        }
    }

    private func configuration(for size: WindowPixelSize) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.captureResolution = .best
        configuration.scalesToFit = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 15)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.showMouseClicks = false
        configuration.capturesAudio = false
        configuration.captureMicrophone = false
        configuration.includeChildWindows = false
        configuration.ignoreShadowsSingleWindow = true
        return configuration
    }
}

@available(macOS 15.2, *)
struct WindowStopRequest {
    enum Completion { case finished, retry, wait }

    private var inFlight = false
    private var canRetryAutomatically = true

    mutating func begin() -> Bool {
        guard !inFlight else { return false }
        inFlight = true
        return true
    }

    mutating func complete(error: (any Error)?) -> Completion {
        inFlight = false
        let code = (error as? SCStreamError)?.code
        if error == nil || code == .attemptToStopStreamState || code == .userStopped || code == .systemStoppedStream {
            return .finished
        }
        guard canRetryAutomatically else { return .wait }
        canRetryAutomatically = false
        return .retry
    }
}

@available(macOS 15.2, *)
private final class WindowCaptureCallbacks: NSObject, SCContentSharingPickerObserver, SCStreamDelegate,
    @unchecked Sendable {
    // ScreenCaptureKit can call off the main thread. The owner is only accessed on the main actor.
    private weak var owner: WindowCapture?
    let frames = WindowFrameBuffer()
    let usesPicker: Bool

    init(owner: WindowCapture, usesPicker: Bool) {
        self.owner = owner
        self.usesPicker = usesPicker
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        if stream != nil {
            // Treat an unexpected change to an existing selection as termination.
            stop(result: .failed)
        } else {
            Task { @MainActor in owner?.selectionMade(filter, for: self) }
        }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        stop(result: .idle)
    }

    func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        stop(result: .failed)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let code = (error as? SCStreamError)?.code
        let result: WindowCaptureState = code == .userStopped || code == .systemStoppedStream ? .idle : .failed
        streamEnded(result: result)
    }

    func streamDidBecomeInactive(_ stream: SCStream) {
        stop(result: .idle)
    }

    func streamEnded(result: WindowCaptureState) {
        frames.close()
        Task { @MainActor in owner?.streamStopped(self, result: result) }
    }

    func windowResized(to size: WindowPixelSize) {
        Task { @MainActor in owner?.resize(to: size, observer: self) }
    }

    private func stop(result: WindowCaptureState) {
        frames.close()
        Task { @MainActor in owner?.stop(self, result: result) }
    }
}

enum CaptureFrameScope {
    case window(UInt32)
    case display(UInt32, screenRect: CGRect, sourceScale: CGFloat)

    var source: CaptureSource {
        switch self {
        case let .window(id): .window(id)
        case let .display(id, _, _): .display(id)
        }
    }

    func screenRect(reported: CGRect?, sourceScale: CGFloat) -> CGRect? {
        switch self {
        case .window:
            return reported
        case let .display(_, fixedRect, fixedScale):
            guard sourceScale == fixedScale else { return nil }
            let localRect = CGRect(origin: .zero, size: fixedRect.size)
            guard reported == nil || reported == .zero || reported == fixedRect || reported == localRect else { return nil }
            return fixedRect
        }
    }
}

@available(macOS 15.2, *)
private final class WindowFrameOutput: NSObject, SCStreamOutput {
    private let scope: CaptureFrameScope
    private let observer: WindowCaptureCallbacks

    // Only accessed on the serial sample queue.
    private var lastResizeRequest: WindowPixelSize?

    init(scope: CaptureFrameScope, observer: WindowCaptureCallbacks) {
        self.scope = scope
        self.observer = observer
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, observer.frames.isOpen else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let info = attachments.first,
              let rawStatus = (info[.status] as? NSNumber)?.intValue,
              let status = SCFrameStatus(rawValue: rawStatus) else {
            observer.frames.replace(with: nil)
            return
        }
        if status == .stopped {
            observer.streamEnded(result: .idle)
            return
        }
        let reportedRect = rect(from: info[.screenRect])
        let reportedScale = (info[.scaleFactor] as? NSNumber).map { CGFloat($0.doubleValue) }
        if status == .idle {
            if let frame = observer.frames.latest {
                let idleRect = reportedRect.flatMap { $0.isEmpty ? nil : $0 } ?? frame.screenRect
                let idleScale = reportedScale ?? frame.sourceScale
                if scope.screenRect(reported: idleRect, sourceScale: idleScale) != frame.screenRect
                    || idleScale != frame.sourceScale {
                    observer.frames.replace(with: nil)
                }
            }
            return
        }
        guard status == .complete, sample.isValid,
              let image = sample.imageBuffer,
              let scale = reportedScale,
              let screenRect = scope.screenRect(reported: reportedRect, sourceScale: scale),
              let contentRect = rect(from: info[.contentRect]),
              let contentScale = (info[.contentScale] as? NSNumber)?.doubleValue else {
            observer.frames.replace(with: nil)
            return
        }

        let bufferWidth = CVPixelBufferGetWidth(image)
        let bufferHeight = CVPixelBufferGetHeight(image)
        guard let geometry = WindowFrameGeometry(
            screenRect: screenRect, contentRect: contentRect, sourceScale: scale,
            contentScale: CGFloat(contentScale), bufferWidth: bufferWidth, bufferHeight: bufferHeight
        ) else {
            observer.frames.replace(with: nil)
            if case .window = scope,
               let size = WindowPixelSize(screenRect: screenRect, scale: scale), size != lastResizeRequest,
               size.width > bufferWidth || size.height > bufferHeight {
                lastResizeRequest = size
                observer.windowResized(to: size)
            }
            return
        }

        lastResizeRequest = nil
        observer.frames.replaceByConverting(screenRect: geometry.screenRect, sourceScale: scale) {
            guard let raster = geometry.makeRaster(from: image) else { return nil }
            return CapturedWindowFrame(
                source: scope.source, screenRect: geometry.screenRect, raster: raster, sourceScale: scale
            )
        }
    }

    private func rect(from attachment: Any?) -> CGRect? {
        if let rect = attachment as? CGRect { return rect }
        guard let dictionary = attachment as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: dictionary as CFDictionary)
    }
}

final class WindowFrameBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let conversionLock = NSLock()
    private var isAccepting = true
    private var frame: CapturedWindowFrame?

    var isOpen: Bool { lock.withLock { isAccepting } }
    var latest: CapturedWindowFrame? { lock.withLock { frame } }

    func replace(with frame: CapturedWindowFrame?) {
        lock.withLock {
            if isAccepting { self.frame = frame }
        }
    }

    func replaceByConverting(
        screenRect: CGRect, sourceScale: CGFloat, _ convert: () -> CapturedWindowFrame?
    ) {
        conversionLock.withLock {
            let admitted = lock.withLock {
                guard isAccepting else { return false }
                if let frame, frame.screenRect != screenRect || frame.sourceScale != sourceScale {
                    self.frame = nil
                }
                return true
            }
            if admitted { replace(with: convert()) }
        }
    }

    func close() {
        lock.withLock {
            isAccepting = false
            frame = nil
        }
        // Close admission before waiting for a conversion already reading pixels.
        conversionLock.withLock {}
    }
}

private struct WindowPixelSize: Equatable, Sendable {
    let width: Int
    let height: Int

    init?(screenRect: CGRect, scale: CGFloat) {
        guard screenRect.origin.x.isFinite, screenRect.origin.y.isFinite,
              scale.isFinite, (1...4).contains(scale),
              let width = wholePixel(screenRect.width * scale), width > 0,
              let height = wholePixel(screenRect.height * scale), height > 0,
              width <= Int.max / 4 / height else { return nil }
        self.width = width
        self.height = height
    }
}

struct WindowFrameGeometry {
    let screenRect: CGRect
    let pixelRect: CGRect

    init?(
        screenRect: CGRect, contentRect: CGRect, sourceScale: CGFloat, contentScale: CGFloat,
        bufferWidth: Int, bufferHeight: Int
    ) {
        guard abs(contentScale - 1) < 0.0001,
              let size = WindowPixelSize(screenRect: screenRect, scale: sourceScale),
              wholePixel(contentRect.width * sourceScale) == size.width,
              wholePixel(contentRect.height * sourceScale) == size.height,
              let x = wholePixel(contentRect.minX * sourceScale), x >= 0,
              let y = wholePixel(contentRect.minY * sourceScale), y >= 0,
              size.width <= bufferWidth, size.height <= bufferHeight,
              x <= bufferWidth - size.width, y <= bufferHeight - size.height else { return nil }
        self.screenRect = screenRect
        pixelRect = CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    func makeRaster(from buffer: CVPixelBuffer) -> PixelRaster? {
        let x = Int(pixelRect.minX), y = Int(pixelRect.minY)
        let width = Int(pixelRect.width), height = Int(pixelRect.height)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              x + width <= CVPixelBufferGetWidth(buffer), y + height <= CVPixelBufferGetHeight(buffer),
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let address = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        var input = vImage_Buffer(
            data: address.advanced(by: y * stride + x * 4), height: vImagePixelCount(height),
            width: vImagePixelCount(width), rowBytes: stride
        )
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let status = rgba.withUnsafeMutableBytes { bytes in
            var output = vImage_Buffer(
                data: bytes.baseAddress, height: input.height, width: input.width, rowBytes: width * 4
            )
            return vImagePermuteChannels_ARGB8888(&input, &output, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags))
        }
        guard status == kvImageNoError else { return nil }
        return PixelRaster(width: width, height: height, rgba: rgba)
    }
}

private func wholePixel(_ coordinate: CGFloat) -> Int? {
    let rounded = coordinate.rounded()
    guard abs(coordinate - rounded) < 0.0001 else { return nil }
    return Int(exactly: rounded)
}
