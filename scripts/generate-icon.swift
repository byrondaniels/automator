import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("Assets", isDirectory: true)
let iconset = assets.appendingPathComponent("AppIcon.iconset", isDirectory: true)
let fileManager = FileManager.default

try? fileManager.removeItem(at: iconset)
try fileManager.createDirectory(at: iconset, withIntermediateDirectories: true)

struct IconSize {
    let points: Int
    let scale: Int

    var pixels: Int { points * scale }
    var filename: String {
        scale == 1
            ? "icon_\(points)x\(points).png"
            : "icon_\(points)x\(points)@\(scale)x.png"
    }
}

let sizes = [
    IconSize(points: 16, scale: 1),
    IconSize(points: 16, scale: 2),
    IconSize(points: 32, scale: 1),
    IconSize(points: 32, scale: 2),
    IconSize(points: 128, scale: 1),
    IconSize(points: 128, scale: 2),
    IconSize(points: 256, scale: 1),
    IconSize(points: 256, scale: 2),
    IconSize(points: 512, scale: 1),
    IconSize(points: 512, scale: 2)
]

for size in sizes {
    let image = drawRobotOwlIcon(size: CGFloat(size.pixels))
    let url = iconset.appendingPathComponent(size.filename)
    try writePNG(image, to: url)
}

func drawRobotOwlIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let unit = size / 1024.0

    let background = NSBezierPath(roundedRect: rect.insetBy(dx: 36 * unit, dy: 36 * unit), xRadius: 220 * unit, yRadius: 220 * unit)
    NSGradient(colors: [
        NSColor(calibratedRed: 0.03, green: 0.07, blue: 0.10, alpha: 1),
        NSColor(calibratedRed: 0.02, green: 0.34, blue: 0.36, alpha: 1),
        NSColor(calibratedRed: 0.11, green: 0.63, blue: 0.62, alpha: 1)
    ])?.draw(in: background, angle: 42)

    NSColor(calibratedWhite: 1, alpha: 0.10).setStroke()
    background.lineWidth = 10 * unit
    background.stroke()

    drawPath([
        CGPoint(x: 274, y: 694),
        CGPoint(x: 202, y: 832),
        CGPoint(x: 348, y: 778),
        CGPoint(x: 512, y: 826),
        CGPoint(x: 676, y: 778),
        CGPoint(x: 822, y: 832),
        CGPoint(x: 750, y: 694),
        CGPoint(x: 736, y: 378),
        CGPoint(x: 512, y: 206),
        CGPoint(x: 288, y: 378)
    ], unit: unit, fill: NSColor(calibratedRed: 0.73, green: 0.82, blue: 0.86, alpha: 1))

    drawPath([
        CGPoint(x: 308, y: 668),
        CGPoint(x: 252, y: 776),
        CGPoint(x: 366, y: 728),
        CGPoint(x: 512, y: 770),
        CGPoint(x: 658, y: 728),
        CGPoint(x: 772, y: 776),
        CGPoint(x: 716, y: 668),
        CGPoint(x: 702, y: 406),
        CGPoint(x: 512, y: 260),
        CGPoint(x: 322, y: 406)
    ], unit: unit, fill: NSColor(calibratedRed: 0.12, green: 0.18, blue: 0.22, alpha: 1))

    drawOval(x: 300, y: 494, width: 250, height: 250, unit: unit, fill: NSColor(calibratedRed: 0.87, green: 0.95, blue: 0.96, alpha: 1))
    drawOval(x: 474, y: 494, width: 250, height: 250, unit: unit, fill: NSColor(calibratedRed: 0.87, green: 0.95, blue: 0.96, alpha: 1))
    drawOval(x: 356, y: 552, width: 132, height: 132, unit: unit, fill: NSColor(calibratedRed: 0.02, green: 0.06, blue: 0.08, alpha: 1))
    drawOval(x: 536, y: 552, width: 132, height: 132, unit: unit, fill: NSColor(calibratedRed: 0.02, green: 0.06, blue: 0.08, alpha: 1))
    drawOval(x: 388, y: 584, width: 68, height: 68, unit: unit, fill: NSColor(calibratedRed: 0.25, green: 0.96, blue: 0.91, alpha: 1))
    drawOval(x: 568, y: 584, width: 68, height: 68, unit: unit, fill: NSColor(calibratedRed: 0.25, green: 0.96, blue: 0.91, alpha: 1))
    drawOval(x: 412, y: 608, width: 22, height: 22, unit: unit, fill: .white)
    drawOval(x: 592, y: 608, width: 22, height: 22, unit: unit, fill: .white)

    drawPath([
        CGPoint(x: 512, y: 520),
        CGPoint(x: 456, y: 456),
        CGPoint(x: 512, y: 416),
        CGPoint(x: 568, y: 456)
    ], unit: unit, fill: NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.20, alpha: 1))

    let chest = NSBezierPath(roundedRect: NSRect(x: 400 * unit, y: 306 * unit, width: 224 * unit, height: 154 * unit), xRadius: 48 * unit, yRadius: 48 * unit)
    NSColor(calibratedRed: 0.74, green: 0.85, blue: 0.88, alpha: 1).setFill()
    chest.fill()

    NSColor(calibratedRed: 0.08, green: 0.18, blue: 0.20, alpha: 1).setStroke()
    for offset in [0, 44, 88] {
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 444 * unit, y: CGFloat(350 + offset) * unit))
        line.line(to: NSPoint(x: 580 * unit, y: CGFloat(350 + offset) * unit))
        line.lineWidth = 12 * unit
        line.lineCapStyle = .round
        line.stroke()
    }

    NSColor(calibratedRed: 0.28, green: 0.98, blue: 0.90, alpha: 1).setFill()
    for point in [CGPoint(x: 374, y: 450), CGPoint(x: 650, y: 450), CGPoint(x: 512, y: 322)] {
        drawOval(x: point.x - 18, y: point.y - 18, width: 36, height: 36, unit: unit, fill: NSColor(calibratedRed: 0.28, green: 0.98, blue: 0.90, alpha: 1))
    }

    drawCircuit(from: CGPoint(x: 374, y: 450), to: CGPoint(x: 420, y: 420), unit: unit)
    drawCircuit(from: CGPoint(x: 650, y: 450), to: CGPoint(x: 604, y: 420), unit: unit)
    drawCircuit(from: CGPoint(x: 512, y: 322), to: CGPoint(x: 512, y: 384), unit: unit)

    image.unlockFocus()
    return image
}

func drawPath(_ points: [CGPoint], unit: CGFloat, fill: NSColor) {
    guard let first = points.first else { return }
    let path = NSBezierPath()
    path.move(to: NSPoint(x: first.x * unit, y: first.y * unit))
    for point in points.dropFirst() {
        path.line(to: NSPoint(x: point.x * unit, y: point.y * unit))
    }
    path.close()
    fill.setFill()
    path.fill()
}

func drawOval(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, unit: CGFloat, fill: NSColor) {
    let path = NSBezierPath(ovalIn: NSRect(x: x * unit, y: y * unit, width: width * unit, height: height * unit))
    fill.setFill()
    path.fill()
}

func drawCircuit(from: CGPoint, to: CGPoint, unit: CGFloat) {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: from.x * unit, y: from.y * unit))
    path.line(to: NSPoint(x: to.x * unit, y: to.y * unit))
    NSColor(calibratedRed: 0.28, green: 0.98, blue: 0.90, alpha: 1).setStroke()
    path.lineWidth = 8 * unit
    path.lineCapStyle = .round
    path.stroke()
}

func writePNG(_ image: NSImage, to url: URL) throws {
    guard let tiff = image.tiffRepresentation,
          let bitmap = NSBitmapImageRep(data: tiff),
          let png = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: url, options: [.atomic])
}
