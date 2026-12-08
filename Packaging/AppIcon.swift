import AppKit

func drawIcon(size: Int) throws -> Data {
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }

    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 58, y: 58, width: 908, height: 908),
                      cornerWidth: 210, cornerHeight: 210, transform: nil)
    context.addPath(tile)
    context.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1))
    context.fillPath()

    let box = CGRect(x: 300, y: 282, width: 424, height: 460)
    context.setFillColor(CGColor(red: 0.16, green: 0.19, blue: 0.24, alpha: 1))
    context.fill(box)

    let accent = CGColor(red: 1, green: 0.73, blue: 0.32, alpha: 1)
    context.setStrokeColor(accent)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(52)

    for corner in [CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.minY)] {
        let direction: CGFloat = corner.x == box.minX ? 1 : -1
        context.addLines(between: [
            CGPoint(x: corner.x, y: corner.y - direction * 112),
            corner,
            CGPoint(x: corner.x + direction * 112, y: corner.y),
        ])
        context.strokePath()
    }

    context.setStrokeColor(CGColor(red: 0.95, green: 0.97, blue: 1, alpha: 1))
    context.setLineWidth(28)
    context.move(to: CGPoint(x: box.minX, y: box.midY))
    context.addLine(to: CGPoint(x: box.maxX, y: box.midY))
    for x in [box.minX, box.midX, box.maxX] {
        let halfHeight: CGFloat = x == box.midX ? 26 : 58
        context.move(to: CGPoint(x: x, y: box.midY - halfHeight))
        context.addLine(to: CGPoint(x: x, y: box.midY + halfHeight))
    }
    context.strokePath()

    guard let image = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

let iconset = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: false)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let filename = "icon_\(size)x\(size)\(suffix).png"
        try drawIcon(size: size * scale).write(to: iconset.appendingPathComponent(filename))
    }
}
