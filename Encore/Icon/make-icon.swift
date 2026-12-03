//
//  make-icon.swift
//  Encore
//
//  Created by Dhimant Soni on 12/3/26.
//

// Draws Encore's app icon (DESIGN.md → App icon): a replay loop curling around a vinyl
// record, with a play mark on the label. Renders every macOS size from the shapes, so
// small sizes stay sharp.
//
//   swift Encore/Icon/make-icon.swift Encore/Encore/Assets.xcassets/AppIcon.appiconset

import AppKit
import CoreGraphics

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
}

/// Draws on a 1024-point canvas, y pointing down (Apple's macOS icon grid: an 824pt body).
func draw(_ c: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    let center = CGPoint(x: 512, y: 512)

    // Body with a soft drop shadow, dark charcoal lit from above.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.35))
    c.addPath(bodyPath); c.setFillColor(color(0x1C1C1B)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(bodyPath); c.clip()
    c.drawLinearGradient(gradient([color(0x3B3B39), color(0x1A1A19)]),
                         start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    c.restoreGState()

    // The record: a dark disc with faint grooves and a sheen.
    let disc = CGRect(x: center.x - 262, y: center.y - 262, width: 524, height: 524)
    c.saveGState()
    c.addEllipse(in: disc); c.clip()
    c.drawRadialGradient(gradient([color(0x4C4C49), color(0x2A2A28)]),
                         startCenter: CGPoint(x: 470, y: 440), startRadius: 0,
                         endCenter: center, endRadius: 262, options: [.drawsAfterEndLocation])
    for r in stride(from: 140.0, through: 250, by: 22) {
        c.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }
    c.setStrokeColor(color(0xFFFFFF, 0.07)); c.setLineWidth(4); c.strokePath()
    // Light catching the grooves: two opposite wedges.
    for start in [-2.4, 0.74] {
        c.move(to: center)
        c.addArc(center: center, radius: 262, startAngle: start, endAngle: start + 0.55, clockwise: false)
        c.closePath()
    }
    c.setFillColor(color(0xFFFFFF, 0.06)); c.fillPath()
    c.restoreGState()

    // The replay loop: an amber arc around the record, clockwise from the top, ending in an arrowhead.
    let amber = gradient([color(0xF7B84B), color(0xE5861A)])
    let radius: CGFloat = 318, start = -CGFloat.pi / 2, end = start + 1.66 * .pi
    let loop = CGMutablePath()
    loop.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
    // Butt ends so the arrowhead sits flush; the start gets its own round cap.
    let stroked = loop.copy(strokingWithWidth: 52, lineCap: .butt, lineJoin: .round, miterLimit: 10)
    let cap = CGPath(ellipseIn: CGRect(x: center.x - 26, y: center.y - radius - 26, width: 52, height: 52), transform: nil)
    let tip = CGPoint(x: center.x + radius * cos(end), y: center.y + radius * sin(end))
    let along = CGPoint(x: -sin(end), y: cos(end))          // direction of travel
    let across = CGPoint(x: cos(end), y: sin(end))           // outward
    let head = CGMutablePath()
    head.move(to: CGPoint(x: tip.x + along.x * 92, y: tip.y + along.y * 92))
    head.addLine(to: CGPoint(x: tip.x + across.x * 68 - along.x * 2, y: tip.y + across.y * 68 - along.y * 2))
    head.addLine(to: CGPoint(x: tip.x - across.x * 68 - along.x * 2, y: tip.y - across.y * 68 - along.y * 2))
    head.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: 6), blur: 14, color: color(0x000000, 0.4))
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    // Each piece filled on its own: overlapping paths in one clip would cancel out.
    for piece in [stroked, cap, head as CGPath] {
        c.saveGState()
        c.addPath(piece); c.clip()
        c.drawLinearGradient(amber, start: CGPoint(x: 512, y: 150), end: CGPoint(x: 512, y: 880), options: [])
        c.restoreGState()
    }
    c.endTransparencyLayer()
    c.restoreGState()

    // The label, with a play mark (nudged right so it looks centered).
    let label = CGRect(x: center.x - 108, y: center.y - 108, width: 216, height: 216)
    c.saveGState()
    c.addEllipse(in: label); c.clip()
    c.drawLinearGradient(amber, start: CGPoint(x: 512, y: label.minY), end: CGPoint(x: 512, y: label.maxY), options: [])
    c.restoreGState()
    c.move(to: CGPoint(x: 487, y: 457)); c.addLine(to: CGPoint(x: 567, y: 512)); c.addLine(to: CGPoint(x: 487, y: 567))
    c.closePath()
    c.setLineJoin(.round); c.setLineWidth(14)
    c.setFillColor(color(0x22221F)); c.setStrokeColor(color(0x22221F))
    c.drawPath(using: .fillStroke)
}

func png(pixels: Int) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    let scale = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels)); ctx.scaleBy(x: scale, y: -scale) // y down
    draw(ctx)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try! png(pixels: size * scale).write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "scale": "\(scale)x", "size": "\(size)x\(size)", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("Contents.json"))
print("wrote \(images.count) sizes to \(output.path)")
