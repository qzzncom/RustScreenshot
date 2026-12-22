import AppKit

// A porcelain camera frame and a single coral brush stroke on tinted glass.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
func ink(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255,
        alpha: alpha)
}
for points in [16, 32, 128, 256, 512] {
    for multiple in [1, 2] {
        let px = points * multiple
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
        NSGraphicsContext.saveGraphicsState()
        let g = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = g
        g.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        let tile = NSBezierPath(roundedRect: NSRect(x: 98, y: 98, width: 828, height: 828), xRadius: 190, yRadius: 190)
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -16)
        shadow.shadowBlurRadius = 26
        shadow.shadowColor = ink(0x152339, 0.32)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        ink(0x344057).setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors: [ink(0x97ADC4), ink(0x52647A), ink(0x30374E)])!.draw(in: tile, angle: -68)
        ink(0xffffff, 0.42).setStroke()
        tile.lineWidth = 6
        tile.stroke()
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        let frame = NSBezierPath()
        for x in [-1, 1] {
            for y in [-1, 1] {
                func p(_ a: CGFloat, _ b: CGFloat) -> NSPoint {
                    NSPoint(x: 512 + CGFloat(x) * a, y: 512 + CGFloat(y) * b)
                }
                frame.move(to: p(128, 232))
                frame.line(to: p(172, 232))
                frame.curve(to: p(258, 146), controlPoint1: p(235, 232), controlPoint2: p(258, 210))
                frame.line(to: p(258, 97))
            }
        }
        frame.lineCapStyle = .round
        frame.lineWidth = 62
        ink(0xF9FBFF).setStroke()
        frame.stroke()
        let pen = NSBezierPath()
        pen.move(to: .init(x: 286, y: 459))
        pen.curve(to: .init(x: 550, y: 603), controlPoint1: .init(x: 425, y: 564), controlPoint2: .init(x: 579, y: 669))
        pen.curve(to: .init(x: 443, y: 425), controlPoint1: .init(x: 524, y: 550), controlPoint2: .init(x: 398, y: 369))
        pen.curve(to: .init(x: 703, y: 537), controlPoint1: .init(x: 508, y: 456), controlPoint2: .init(x: 582, y: 515))
        pen.lineCapStyle = .round
        pen.lineJoinStyle = .round
        pen.lineWidth = 64
        ink(0xFFB19B).setStroke()
        pen.stroke()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)" + (multiple == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
