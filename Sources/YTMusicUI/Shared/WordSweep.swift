//
//  WordSweep.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI

/// Draws a line's syllables dimmed, with a soft-edged light sweeping across each one as
/// it's sung (sung words also rise a little), as Apple Music does.
nonisolated struct WordSweep: TextRenderer {
    var time: TimeInterval
    var syllables: [TimedLyrics.Syllable]
    /// Brightness of sung words (lower while paused); the rest are at `unsung`.
    var sung: Double
    var unsung = 0.36

    /// Width of the sweep's soft edge.
    private static let feather: CGFloat = 14

    struct Index: TextAttribute { let value: Int }

    /// The syllables as one Text, each tagged with its index so `draw` can time it.
    static func text(_ syllables: [TimedLyrics.Syllable]) -> Text {
        syllables.indices.reduce(Text(verbatim: "")) { text, i in
            Text("\(text)\(Text(verbatim: syllables[i].text).customAttribute(Index(value: i)))")
        }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let i = run[Index.self]?.value, syllables.indices.contains(i) else {
                    context.draw(run)
                    continue
                }
                let syllable = syllables[i]
                let progress = min(max((time - syllable.start) / max(syllable.end - syllable.start, 0.01), 0), 1)
                var ctx = context
                ctx.translateBy(x: 0, y: -2 * progress)
                if progress >= 1 {
                    ctx.opacity = sung
                    ctx.draw(run)
                    continue
                }
                var dim = ctx
                dim.opacity = unsung
                dim.draw(run)
                guard progress > 0 else { continue }
                let bounds = run.typographicBounds.rect
                let front = bounds.minX - Self.feather + (bounds.width + Self.feather) * progress
                ctx.drawLayer { layer in
                    layer.opacity = sung
                    layer.draw(run)
                    layer.blendMode = .destinationIn
                    layer.fill(Path(bounds.insetBy(dx: -4, dy: -8)),
                               with: .linearGradient(Gradient(colors: [.white, .clear]),
                                                     startPoint: CGPoint(x: front, y: 0),
                                                     endPoint: CGPoint(x: front + Self.feather, y: 0)))
                }
            }
        }
    }
}
