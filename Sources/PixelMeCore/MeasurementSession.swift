import CoreGraphics

package typealias DisplayID = UInt32

package struct PointerLocation {
    package let displayID: DisplayID
    package let point: CGPoint
    package let geometry: DisplayGeometry

    package init(displayID: DisplayID, point: CGPoint, geometry: DisplayGeometry) {
        self.displayID = displayID
        self.point = point
        self.geometry = geometry
    }
}

package struct PinnedMeasurement {
    package let displayID: DisplayID
    package let measurement: ScreenMeasurement
}

package struct MeasurementSession {
    package private(set) var isActive = false
    package private(set) var tool = MeasurementTool.area
    package private(set) var pins: [PinnedMeasurement] = []
    private var undone: [PinnedMeasurement] = []
    private var anchor: PointerLocation?
    private var pointer: PointerLocation?

    package var isDragging: Bool { anchor != nil }

    package init() {}

    package mutating func begin(_ tool: MeasurementTool) {
        isActive = true
        self.tool = tool
        anchor = nil
        pointer = nil
    }

    package mutating func end() {
        isActive = false
        anchor = nil
        pointer = nil
    }

    package mutating func move(to location: PointerLocation) {
        guard isActive, anchor == nil || anchor?.displayID == location.displayID else { return }
        pointer = location
    }

    package mutating func leave(displayID: DisplayID) {
        if anchor == nil, pointer?.displayID == displayID {
            pointer = nil
        }
    }

    package mutating func mouseDown(at location: PointerLocation) {
        guard isActive else { return }
        anchor = location
        pointer = location
    }

    package mutating func mouseUp(at location: PointerLocation) {
        guard isActive, let start = anchor else { return }
        anchor = nil
        pointer = location
        guard start.displayID == location.displayID,
              let measurement = ScreenMeasurement(tool: tool, from: start.point, to: location.point, on: start.geometry) else {
            return
        }
        pins.append(PinnedMeasurement(displayID: start.displayID, measurement: measurement))
        undone.removeAll()
    }

    package mutating func escape() {
        if isDragging {
            anchor = nil
        } else {
            end()
        }
    }

    package mutating func undo() {
        if let latest = pins.popLast() { undone.append(latest) }
    }

    package mutating func redo() {
        if let latest = undone.popLast() { pins.append(latest) }
    }

    package mutating func clear() {
        pins.removeAll()
        undone.removeAll()
    }

    package func preview(on displayID: DisplayID) -> ScreenMeasurement? {
        guard isActive, let pointer, pointer.displayID == displayID else { return nil }
        if tool == .crosshair {
            return ScreenMeasurement(tool: tool, from: pointer.point, to: pointer.point, on: pointer.geometry)
        }
        guard let anchor else { return nil }
        return ScreenMeasurement(tool: tool, from: anchor.point, to: pointer.point, on: anchor.geometry)
    }
}
