// Draws the Sundial icon layers as 1024x1024 transparent PNGs: a dial plate seen in perspective,
// a gnomon standing on it, and the shadow the sun (top right) casts toward the lower left.
import AppKit

let S: CGFloat = 1024
let out = URL(fileURLWithPath: CommandLine.arguments[1])

func layer(_ name: String, _ draw: (CGContext) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    draw(ctx)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appending(path: "\(name).png"))
}

let c = CGPoint(x: 512, y: 400)      // plate centre
let rx: CGFloat = 345, ry: CGFloat = 165
let thickness: CGFloat = 46
let ink = NSColor(red: 0.17, green: 0.11, blue: 0.24, alpha: 1).cgColor

func onPlate(_ angle: CGFloat, _ k: CGFloat) -> CGPoint {
    CGPoint(x: c.x + rx * k * sin(angle), y: c.y + ry * k * cos(angle))
}

layer("sun") { ctx in
    ctx.setFillColor(NSColor(red: 1.0, green: 0.87, blue: 0.45, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: 690, y: 690, width: 200, height: 200))
}

// Side of the plate, so it reads as a solid disc rather than a flat ellipse.
layer("rim") { ctx in
    ctx.setFillColor(NSColor(red: 0.98, green: 0.80, blue: 0.74, alpha: 1).cgColor)
    let top = CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)
    ctx.fillEllipse(in: top.offsetBy(dx: 0, dy: -thickness))
    ctx.fill(CGRect(x: c.x - rx, y: c.y - thickness, width: rx * 2, height: thickness))
}

layer("plate") { ctx in
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
    // Hour marks on the far half only, where a real dial has them, and in perspective.
    ctx.setStrokeColor(NSColor(red: 0.93, green: 0.45, blue: 0.45, alpha: 1).cgColor)
    ctx.setLineCap(.round)
    for step in 0...12 {
        let angle = -CGFloat.pi / 2 + CGFloat(step) / 12 * .pi
        let major = step % 3 == 0
        ctx.setLineWidth(major ? 20 : 13)
        ctx.move(to: onPlate(angle, major ? 0.68 : 0.76))
        ctx.addLine(to: onPlate(angle, 0.88))
        ctx.strokePath()
    }
}

// Seen slightly from the east, so the blade shows its face instead of its edge.
let base = CGPoint(x: c.x - 30, y: c.y - 55)
let back = CGPoint(x: c.x + 70, y: c.y + 85)
let apex = CGPoint(x: c.x + 70, y: c.y + 85 + 270)

layer("shadow") { ctx in
    ctx.setFillColor(ink)
    ctx.move(to: base)
    ctx.addLine(to: back)
    ctx.addLine(to: CGPoint(x: c.x - 245, y: c.y - 85))
    ctx.closePath()
    ctx.fillPath()
}

// Gnomon: a blade with a lit face and a darker edge.
layer("gnomon") { ctx in
    ctx.setFillColor(NSColor(red: 1.0, green: 0.62, blue: 0.36, alpha: 1).cgColor)
    ctx.move(to: base)
    ctx.addLine(to: back)
    ctx.addLine(to: apex)
    ctx.closePath()
    ctx.fillPath()
    ctx.setFillColor(NSColor(red: 0.86, green: 0.36, blue: 0.27, alpha: 1).cgColor)
    ctx.move(to: base)
    ctx.addLine(to: apex)
    ctx.addLine(to: CGPoint(x: apex.x + 22, y: apex.y - 8))
    ctx.addLine(to: CGPoint(x: base.x + 22, y: base.y + 2))
    ctx.closePath()
    ctx.fillPath()
}
