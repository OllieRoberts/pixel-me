import CoreGraphics

package struct WindowProbeReading: Equatable {
    package struct Span: Equatable {
        package let start: CGPoint
        package let end: CGPoint
        package let pixels: Int
        package let points: CGFloat
    }

    package let cursor: CGPoint
    package let horizontal: Span?
    package let vertical: Span?
}

package struct WindowProbeGeometry {
    package let screenRect: CGRect
    package let sourceScale: CGFloat

    package init(screenRect: CGRect, sourceScale: CGFloat) {
        self.screenRect = screenRect
        self.sourceScale = sourceScale
    }

    package func reading(at pointer: CGPoint, in raster: PixelRaster, displayOrigin: CGPoint) -> WindowProbeReading? {
        guard sourceScale.isFinite, sourceScale > 0,
              pointer.x.isFinite, pointer.y.isFinite, screenRect.contains(pointer),
              abs(screenRect.width * sourceScale - CGFloat(raster.width)) <= 1,
              abs(screenRect.height * sourceScale - CGFloat(raster.height)) <= 1 else { return nil }

        let columnWidth = screenRect.width / CGFloat(raster.width)
        let rowHeight = screenRect.height / CGFloat(raster.height)
        let column = min(raster.width - 1, Int((pointer.x - screenRect.minX) / columnWidth))
        let row = min(raster.height - 1, Int((pointer.y - screenRect.minY) / rowHeight))
        guard let probe = raster.probe(x: column, y: row) else { return nil }

        let origin = CGPoint(x: screenRect.minX - displayOrigin.x, y: screenRect.minY - displayOrigin.y)
        let cursor = CGPoint(
            x: origin.x + (CGFloat(column) + 0.5) * columnWidth,
            y: origin.y + (CGFloat(row) + 0.5) * rowHeight
        )
        let horizontal = probe.horizontal.map { span in
            WindowProbeReading.Span(
                start: CGPoint(x: origin.x + CGFloat(span.lowerBound) * columnWidth, y: cursor.y),
                end: CGPoint(x: origin.x + CGFloat(span.upperBound) * columnWidth, y: cursor.y),
                pixels: span.count, points: CGFloat(span.count) / sourceScale
            )
        }
        let vertical = probe.vertical.map { span in
            WindowProbeReading.Span(
                start: CGPoint(x: cursor.x, y: origin.y + CGFloat(span.lowerBound) * rowHeight),
                end: CGPoint(x: cursor.x, y: origin.y + CGFloat(span.upperBound) * rowHeight),
                pixels: span.count, points: CGFloat(span.count) / sourceScale
            )
        }
        return WindowProbeReading(cursor: cursor, horizontal: horizontal, vertical: vertical)
    }
}
