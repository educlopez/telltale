// Draws the Telltale icon layers as 1024x1024 transparent PNGs for Icon Composer.
// Run: swift design/icon-layers.swift <path to Telltale.icon/Assets>
//
// One hue, in the spirit of a sailing telltale: a dark glass pill, and inside it a ribbon
// that trails from faint to bright and ends in a glowing dot, the way a running job leaves a trace.
import AppKit

let S: CGFloat = 1024
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.displayP3)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

func layer(_ name: String, _ draw: (CGContext) -> Void) {
    let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setShouldAntialias(true)
    draw(ctx)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: out.appending(path: "\(name).png"))
}

let pill = CGRect(x: 96, y: 362, width: 832, height: 300)
let midY = pill.midY
let start = pill.minX + 120
let end = pill.maxX - 165

// The pill: deep, warm and dark, so the light inside it glows.
layer("pill") { ctx in
    ctx.addPath(CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil))
    ctx.clip()
    ctx.drawLinearGradient(gradient([(0, color(0.36, 0.14, 0.08)), (1, color(0.18, 0.06, 0.04))]),
                           start: CGPoint(x: 0, y: pill.maxY), end: CGPoint(x: 0, y: pill.minY), options: [])
}

// The ribbon: a wave that grows brighter toward its head.
layer("ribbon") { ctx in
    let path = CGMutablePath()
    let steps = 120
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps)
        let x = start + (end - start) * t
        // The wave calms as it reaches the head, like a ribbon settling in the wind.
        let amplitude = 52 * (1 - t * 0.75)
        let y = midY + sin(t * .pi * 3.2) * amplitude
        i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
    }
    ctx.saveGState()
    // Stroke into the clip with the non-zero rule, so overlapping curves leave no seams.
    ctx.addPath(path)
    ctx.setLineWidth(50)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip(using: .winding)
    // Opaque, fading by colour rather than alpha: Liquid Glass shows seams on varying transparency.
    ctx.drawLinearGradient(gradient([(0, color(0.62, 0.34, 0.20)), (0.5, color(0.92, 0.66, 0.44)), (1, color(1, 0.92, 0.76))]),
                           start: CGPoint(x: start, y: 0), end: CGPoint(x: end, y: 0),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

// The head: a bright dot with a soft glow, where the trace is now.
layer("head") { ctx in
    let p = CGPoint(x: end + 10, y: midY)
    ctx.drawRadialGradient(gradient([(0, color(1, 0.82, 0.55, 0.55)), (1, color(1, 0.70, 0.40, 0))]),
                           startCenter: p, startRadius: 36, endCenter: p, endRadius: 150, options: [])
    ctx.drawRadialGradient(gradient([(0, color(1, 0.98, 0.90)), (0.7, color(1, 0.86, 0.62)), (1, color(1, 0.74, 0.45))]),
                           startCenter: CGPoint(x: p.x - 18, y: p.y + 18), startRadius: 0, endCenter: p, endRadius: 70, options: [])
}
