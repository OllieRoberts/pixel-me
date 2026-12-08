import CoreGraphics

package enum MeasurementTool: Int, CaseIterable {
    case area, distance, crosshair
}

package enum MeasurementUnit: String, CaseIterable {
    case pixels, points
}

package struct DisplayGeometry {
    package let size: CGSize
    package let scale: CGFloat

    package init(size: CGSize, scale: CGFloat) {
        self.size = size
        self.scale = scale
    }

    func alignedPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: align(point.x, limit: size.width),
            y: align(point.y, limit: size.height)
        )
    }

    private func align(_ coordinate: CGFloat, limit: CGFloat) -> CGFloat {
        let withinDisplay = min(max(0, coordinate), limit)
        return min((withinDisplay * scale).rounded() / scale, limit)
    }
}

package struct ScreenMeasurement: Equatable {
    package enum Shape: Equatable {
        case area(CGRect)
        case distance(from: CGPoint, to: CGPoint)
        case crosshair(CGPoint)
    }

    package enum Readout: Equatable {
        case area(width: CGFloat, height: CGFloat)
        case distance(CGFloat)
        case coordinates(x: CGFloat, y: CGFloat)
    }

    package let shape: Shape
    private let scale: CGFloat

    package init?(tool: MeasurementTool, from start: CGPoint, to end: CGPoint, on display: DisplayGeometry) {
        let first = display.alignedPoint(start)
        let last = display.alignedPoint(end)
        let width = abs(last.x - first.x)
        let height = abs(last.y - first.y)

        switch tool {
        case .area:
            guard width > 0, height > 0 else { return nil }
            shape = .area(CGRect(x: min(first.x, last.x), y: min(first.y, last.y), width: width, height: height))
        case .distance:
            guard width > 0 || height > 0 else { return nil }
            let endpoint = width >= height ? CGPoint(x: last.x, y: first.y) : CGPoint(x: first.x, y: last.y)
            shape = .distance(from: first, to: endpoint)
        case .crosshair:
            shape = .crosshair(last)
        }
        scale = display.scale
    }

    package func readout(in unit: MeasurementUnit) -> Readout {
        func value(_ points: CGFloat) -> CGFloat {
            unit == .pixels ? (points * scale).rounded() : points
        }

        switch shape {
        case .area(let rect):
            return .area(width: value(rect.width), height: value(rect.height))
        case .distance(let start, let end):
            return .distance(value(abs(end.x - start.x) + abs(end.y - start.y)))
        case .crosshair(let point):
            return .coordinates(x: value(point.x), y: value(point.y))
        }
    }
}
