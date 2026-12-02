//
//  ArtworkPalette.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import SwiftUI

/// Picks an accent color from artwork, and adjusts it so it stays readable.
enum ArtworkPalette {
    /// Groups the pixels of a 32x32 thumbnail into hue buckets, weighting vivid, bright
    /// pixels most, and returns the average color of the strongest bucket. Returns nil
    /// when the artwork is essentially grey (no bucket has enough vivid pixels).
    static func dominantColor(in image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        struct Bucket { var weight = 0.0, hueX = 0.0, hueY = 0.0, sat = 0.0, bri = 0.0 }
        var buckets = [Bucket](repeating: Bucket(), count: 18)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = NSColor(srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                            blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            guard s > 0.22, b > 0.18 else { continue }
            let w = Double(s * s * b)
            let k = min(Int(h * 18), 17)
            // Average hue as an angle so reds near 0/1 don't cancel out.
            buckets[k].weight += w
            buckets[k].hueX += w * cos(Double(h) * 2 * .pi)
            buckets[k].hueY += w * sin(Double(h) * 2 * .pi)
            buckets[k].sat += w * Double(s)
            buckets[k].bri += w * Double(b)
        }
        // Merge each bucket with its neighbours so a hue split across a boundary still wins.
        let scored = buckets.indices.map { k in
            (k, buckets[k].weight + 0.5 * (buckets[(k + 17) % 18].weight + buckets[(k + 1) % 18].weight))
        }
        guard let (best, score) = scored.max(by: { $0.1 < $1.1 }), score > 6 else { return nil }
        let b = buckets[best]
        guard b.weight > 0 else { return nil }
        var hue = atan2(b.hueY, b.hueX) / (2 * .pi)
        if hue < 0 { hue += 1 }
        return NSColor(hue: hue, saturation: b.sat / b.weight, brightness: b.bri / b.weight, alpha: 1)
    }

    /// Lifts or deepens `color` so it reads as an accent on the current appearance:
    /// bright and moderately saturated on dark surfaces, deeper on light ones.
    static func readable(_ color: NSColor, dark: Bool) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        color.usingColorSpace(.sRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        if dark {
            s = min(max(s, 0.38), 0.72)
            b = max(b, 0.88)
        } else {
            s = min(max(s, 0.55), 0.9)
            b = min(max(b, 0.45), 0.62)
        }
        return Color(hue: h, saturation: s, brightness: b)
    }
}
