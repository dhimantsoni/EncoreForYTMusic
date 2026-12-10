//
//  LyricsPanel.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AVFoundation
import PlayerKit
import SwiftUI
import YTMusicKit

/// Fetches and caches lyrics per song (including "this song has none"). YouTube Music's
/// lyrics by default; with Settings → Playback → Word-by-word lyrics on, Better Lyrics'
/// first, falling back to YouTube Music's when it doesn't have the song.
@MainActor @Observable
public final class LyricsStore {
    public enum Status: Equatable {
        case loading
        case none
        case timed(TimedLyrics)
        case plain(text: String, source: String?)
    }

    @ObservationIgnored private let ytmusic: YTMusic
    private var cache: [String: Status] = [:]

    public init(ytmusic: YTMusic) { self.ytmusic = ytmusic }

    public func status(for videoId: String) -> Status { cache[videoId] ?? .loading }

    /// Forgets every song's lyrics, so they load again (after the lyrics settings change).
    public func reset() { cache = [:] }

    /// `duration` is the player's, for tracks that don't list their length.
    public func load(_ track: Track, duration: TimeInterval?) async {
        let videoId = track.videoId
        if let known = cache[videoId], known != .loading { return }
        cache[videoId] = .loading
        if UserDefaults.standard.bool(forKey: BetterLyrics.enabledKey),
           let length = track.duration ?? duration, length > 0,
           let words = try? await BetterLyrics.lyrics(for: track, duration: length, key: BetterLyrics.apiKey) {
            cache[videoId] = .timed(words)
            return
        }
        do {
            let queue = try await ytmusic.watchQueue(videoId: videoId)
            guard let browseId = queue.lyricsBrowseId, let lyrics = try await ytmusic.lyrics(browseId: browseId)
            else { cache[videoId] = Status.none; return }
            cache[videoId] = lyrics.isTimed
                ? .timed(TimedLyrics(lines: lyrics.lines.map { .init(text: $0.text, start: $0.start, end: $0.end) },
                                     source: lyrics.source))
                : .plain(text: lyrics.text, source: lyrics.source)
        } catch {
            // Leave it unknown so the next open tries again.
            cache[videoId] = nil
        }
    }
}

/// The lyrics panel (DESIGN.md → Lyrics). Every line the same large bold size; only the
/// line being sung is sharp and bright, the rest are dimmed and blurred. With word timing
/// the words light up as they're sung. The list scrolls so the current line sits just
/// above the middle. Click a line to jump to it. Hovering the panel lifts the blur so you
/// can read ahead.
struct LyricsPanel: View {
    let engine: PlayerEngine
    let store: LyricsStore

    @Environment(\.lyricsLook) private var look
    @Environment(\.theme) private var theme
    @State private var artworkColor: NSColor?

    private var highlight: Color {
        switch look.highlight {
        case .white: .white
        case .accent: theme.accent(artwork: nil, dark: true)
        case .artwork: artworkColor.map { Color(nsColor: $0) } ?? .white
        }
    }

    var body: some View {
        Group {
            if let track = engine.currentTrack {
                switch store.status(for: track.videoId) {
                case .loading:
                    Color.clear
                case .none:
                    Text("No lyrics for this song")
                        .themeFont(20, .semibold)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                case .timed(let lyrics):
                    TimedLyricsView(engine: engine, lyrics: lyrics)
                case .plain(let text, let source):
                    PlainLyricsView(text: text, source: source)
                }
            }
        }
        .environment(\.lyricsHighlightColor, highlight)
        .task(id: engine.currentTrack?.videoId) {
            guard let track = engine.currentTrack else { return }
            await store.load(track, duration: engine.duration)
        }
        .task(id: engine.currentTrack?.videoId) {
            guard let track = engine.currentTrack else { artworkColor = nil; return }
            artworkColor = await ArtworkLoader.shared.accent(for: track)
        }
    }
}

// MARK: - Timed

private struct TimedLyricsView: View {
    let engine: PlayerEngine
    let lyrics: TimedLyrics

    @State private var current: Int?
    @State private var hoveringPanel = false
    @State private var extras: [Int: String] = [:]
    @Environment(\.lyricsLook) private var look

    private var playing: Bool { engine.isPlaying || engine.state == .loading }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: look.alignment == .center ? .center : .leading, spacing: 6) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        LyricLineView(line: line, extra: extras[index], state: lineState(index), playing: playing, clock: clock) {
                            engine.seek(to: line.start)
                        }
                        .id(index)
                    }
                    if let source = lyrics.source {
                        Text(source)
                            .themeFont(11, .medium)
                            .foregroundStyle(.secondary)
                            .padding(.top, 24)
                            .padding(.horizontal, 12)
                    }
                }
                // Room to scroll the first and last lines to the reading position.
                .padding(.vertical, 320)
            }
            .mask(EdgeFade())
            .modifier(LyricsExtras(lines: lyrics.lines.map(\.text), extra: look.extra, result: $extras))
            .onHover { hoveringPanel = $0 }
            .onChange(of: current) { _, line in
                withAnimation(.spring(response: 0.7, dampingFraction: 0.9)) {
                    proxy.scrollTo(line ?? 0, anchor: UnitPoint(x: 0, y: 0.38))
                }
            }
            .onAppear { proxy.scrollTo(current ?? 0, anchor: UnitPoint(x: 0, y: 0.38)) }
        }
        // The engine reports time twice a second; lyrics need finer steps, so read the
        // player's clock directly ten times a second while the panel is open.
        .task {
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// The player's own clock, read every frame by the line being sung word by word.
    private func clock() -> TimeInterval {
        let t = engine.avPlayer.currentTime().seconds
        return t.isFinite ? t : 0
    }

    private func tick() {
        let t = engine.avPlayer.currentTime().seconds
        guard t.isFinite else { return }
        let index = lyrics.lineIndex(at: t)
        if index != current { current = index }
    }

    private func lineState(_ index: Int) -> LyricLineView.State {
        if index == current { return playing ? .current : .currentPaused }
        return hoveringPanel ? .readable : .other
    }
}

// MARK: - Plain

private struct PlainLyricsView: View {
    let text: String
    let source: String?
    @Environment(\.lyricsSize) private var lyricsSize
    @Environment(\.lyricsLook) private var look
    @State private var extras: [Int: String] = [:]

    private var lines: [String] { text.components(separatedBy: "\n") }
    private var alignment: Alignment { look.alignment == .center ? .center : .leading }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: look.alignment == .center ? .center : .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    VStack(alignment: alignment.horizontal, spacing: 2) {
                        Text(line.isEmpty ? " " : line)
                            .themeFont((lyricsSize * look.scale).rounded(), .bold)
                            .foregroundStyle(.white.opacity(0.85))
                        if let extra = extras[i] {
                            Text(extra)
                                .themeFont((lyricsSize * look.scale * 0.6).rounded())
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .multilineTextAlignment(look.alignment == .center ? .center : .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: alignment)
                }
                if let source {
                    Text(source)
                        .themeFont(11, .medium)
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.vertical, 120)
        }
        .mask(EdgeFade())
        .modifier(LyricsExtras(lines: lines, extra: look.extra, result: $extras))
    }
}

// MARK: - Pieces

struct LyricLineView: View {
    enum State { case current, currentPaused, other, readable }
    @Environment(\.lyricsSize) private var standardSize
    @Environment(\.lyricsLook) private var look
    @Environment(\.lyricsHighlightColor) private var highlight

    let line: TimedLyrics.Line
    /// Its romanization or translation, shown smaller underneath.
    var extra: String? = nil
    let state: State
    let playing: Bool
    /// The player's clock, read every frame while this line's words are lighting up.
    let clock: () -> TimeInterval
    let action: () -> Void

    @SwiftUI.State private var hovering = false

    private var opacity: Double {
        switch state {
        case .current: 1
        case .currentPaused: 0.7
        case .other: 0.32
        case .readable: 0.5
        }
    }

    private var lyricsSize: CGFloat { (standardSize * look.scale).rounded() }
    private var blur: CGFloat { state == .other ? look.blur : 0 }
    private var isCurrent: Bool { state == .current || state == .currentPaused }
    private var edge: HorizontalAlignment {
        look.alignment == .center ? .center : line.isSecondSinger ? .trailing : .leading
    }
    private var textAlignment: TextAlignment {
        look.alignment == .center ? .center : line.isSecondSinger ? .trailing : .leading
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: edge, spacing: 4) {
                words(line.syllables, text: line.text, size: lyricsSize)
                if !line.background.isEmpty {
                    // Background vocals: smaller, under the line.
                    words(line.background, text: line.backgroundText, size: (lyricsSize * 0.62).rounded())
                }
                if let extra {
                    Text(extra)
                        .font(.system(size: (lyricsSize * 0.6).rounded(), weight: .medium))
                        .foregroundStyle((isCurrent ? highlight : .white).opacity(isCurrent ? 0.75 : opacity * 0.9))
                }
            }
            .blur(radius: blur)
            .multilineTextAlignment(textAlignment)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: edge, vertical: .center))
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(hovering ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.35), value: state)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    /// The line being sung lights up word by word when it has word timing; otherwise
    /// (and for every other line) it's drawn whole at the line's brightness.
    @ViewBuilder
    private func words(_ syllables: [TimedLyrics.Syllable], text: String, size: CGFloat) -> some View {
        let font = Font.system(size: size, weight: .bold)
        if isCurrent, !syllables.isEmpty {
            TimelineView(.animation(paused: !playing)) { _ in
                WordSweep.text(syllables)
                    .font(font)
                    .foregroundStyle(highlight)
                    .textRenderer(WordSweep(time: clock(), syllables: syllables, sung: playing ? 1 : 0.7))
            }
        } else {
            Text(text)
                .font(font)
                .foregroundStyle((isCurrent ? highlight : .white).opacity(opacity))
        }
    }
}

/// Draws a line's syllables dimmed, with a soft-edged light sweeping across each one as
/// it's sung (sung words also rise a little), as Apple Music does.
private struct WordSweep: TextRenderer {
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

/// Fades the top and bottom of a scrolling panel instead of cutting lines off.
private struct EdgeFade: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .white, location: 0.12),
            .init(color: .white, location: 0.82),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}

extension EnvironmentValues {
    /// Lyric line size: 26pt in the now-playing view, smaller in the window's side panel.
    @Entry var lyricsSize: CGFloat = 26
}
