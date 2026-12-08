package struct PixelProbe: Equatable, Sendable {
    // The ranges contain the inside pixels, with the far edge excluded.
    package let horizontal: Range<Int>?
    package let vertical: Range<Int>?
}

/// A tightly packed, top-left-origin raster of display colours in RGBA byte order.
package struct PixelRaster: Sendable {
    package let width: Int
    package let height: Int
    private let rgba: [UInt8]

    package init?(width: Int, height: Int, rgba: [UInt8]) {
        guard width > 0, height > 0 else { return nil }
        let (pixels, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (bytes, byteOverflow) = pixels.multipliedReportingOverflow(by: 4)
        guard !pixelOverflow, !byteOverflow, bytes == rgba.count else { return nil }
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    package func probe(x: Int, y: Int, contrastThreshold: UInt8 = 20) -> PixelProbe? {
        guard (0..<width).contains(x), (0..<height).contains(y), contrastThreshold > 0 else { return nil }
        let threshold = Int(contrastThreshold)
        let horizontal = span(x: x, y: y, axis: .horizontal, threshold: threshold)
        let vertical = span(x: x, y: y, axis: .vertical, threshold: threshold)
        guard horizontal != nil || vertical != nil else { return nil }
        return PixelProbe(horizontal: horizontal, vertical: vertical)
    }

    private enum Axis { case horizontal, vertical }

    private func span(x: Int, y: Int, axis: Axis, threshold: Int) -> Range<Int>? {
        let rowStride = width * 4
        let line = axis == .horizontal
            ? (position: x, length: width, lane: y, laneCount: height, stride: 4, laneStride: rowStride)
            : (position: y, length: height, lane: x, laneCount: width, stride: rowStride, laneStride: 4)
        let centreOffset = y * rowStride + x * 4
        let nearbyLanes = max(0, line.lane - 1)...min(line.laneCount - 1, line.lane + 1)
        let sameColourOffsets = nearbyLanes.map { centreOffset + ($0 - line.lane) * line.laneStride }.filter {
            !contrasts(centreOffset, $0, threshold: threshold)
        }

        // Nearby lines that start on the same colour help reject isolated specks.
        func isEdge(at position: Int) -> Bool {
            let shift = (position - line.position) * line.stride
            var matches = 0
            for offset in sameColourOffsets where contrasts(offset, offset + shift, threshold: threshold) {
                matches += 1
            }
            return matches > sameColourOffsets.count / 2
        }

        guard let leading = (0..<line.position).reversed().first(where: isEdge),
              let trailing = ((line.position + 1)..<line.length).first(where: isEdge) else { return nil }
        return (leading + 1)..<trailing
    }

    private func contrasts(_ first: Int, _ second: Int, threshold: Int) -> Bool {
        abs(Int(rgba[first]) - Int(rgba[second])) >= threshold
            || abs(Int(rgba[first + 1]) - Int(rgba[second + 1])) >= threshold
            || abs(Int(rgba[first + 2]) - Int(rgba[second + 2])) >= threshold
    }
}
