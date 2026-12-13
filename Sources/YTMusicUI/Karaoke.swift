//
//  Karaoke.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/13/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// View → Karaoke (⌘K): the lyrics big across the whole window. The line being sung fills
/// word by word, the line before it fades above and the next two wait below. Songs timed
/// only by line get their words spread across the line, so they fill too. Esc leaves.
struct KaraokeView: View {
    let model: AppModel
    let close: () -> Void

    @AppStorage("karaokeSize") private var size = KaraokeSize.huge
    @AppStorage("karaokeLook") private var look = KaraokeLook.artwork
    @State private var hovering = true
    @State private var lastMove = Date()

    private var engine: PlayerEngine { model.engine }

    var body: some View {
        ZStack {
            if look == .artwork { ArtworkBackdrop(track: engine.currentTrack) } else { Color.black }
            lyrics
                .padding(.horizontal, 60)
            VStack {
                topBar
                Spacer()
                controls
            }
            .padding(20)
            .opacity(hovering ? 1 : 0)
            .animation(.easeOut(duration: 0.3), value: hovering)
        }
        .environment(\.colorScheme, .dark)
        .environment(\.lyricsLook, LyricsLook(scale: 1, alignment: .center, highlight: .white, extra: .none, blur: 0))
        .environment(\.lyricsHighlightColor, .white)
        .environment(\.lyricsSize, size.points)
        .onContinuousHover { phase in
            if case .active = phase { hovering = true; lastMove = Date() }
        }
        // The bar and controls fade out after a few still seconds, so only the words show.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if hovering, Date().timeIntervalSince(lastMove) > 3 { hovering = false }
            }
        }
        .onExitCommand(perform: close)
        .task(id: engine.currentTrack?.videoId) {
            guard let track = engine.currentTrack else { return }
            await model.lyrics.load(track, duration: engine.duration)
        }
    }

    @ViewBuilder private var lyrics: some View {
        if let track = engine.currentTrack {
            switch model.lyrics.status(for: track.videoId) {
            case .loading: Color.clear
            case .none: message("No lyrics for this song")
            case .timed(let lyrics): KaraokeLines(engine: engine, lyrics: lyrics, size: size.points)
            case .plain(let text, _): KaraokePlain(text: text, size: size.points)
            }
        } else {
            message("Play a song to sing along")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 28, weight: .bold)).foregroundStyle(.white.opacity(0.6))
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if let track = engine.currentTrack {
                ArtworkView(track: track, size: 36, cornerRadius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(track.artistLine).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            Picker("Text", selection: $size) {
                ForEach(KaraokeSize.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Text size")
            Picker("Background", selection: $look) {
                Text("Artwork colours").tag(KaraokeLook.artwork)
                Text("Black").tag(KaraokeLook.black)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .help("Full screen")
            Button(action: close) { Image(systemName: "xmark") }
                .help("Leave karaoke (Esc)")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.white)
    }

    private var controls: some View {
        HStack(spacing: 34) {
            Button { engine.previous() } label: { Image(systemName: "backward.fill") }
            Button { engine.togglePlayPause() } label: {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill").frame(width: 30)
            }
            .font(.system(size: 30))
            Button { engine.next() } label: { Image(systemName: "forward.fill") }
        }
        .font(.system(size: 22))
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(height: 44)
    }
}

enum KaraokeSize: String, CaseIterable {
    case large, huge, stage
    var title: String { rawValue.capitalized }
    var points: CGFloat {
        switch self { case .large: 40; case .huge: 56; case .stage: 72 }
    }
}

enum KaraokeLook: String { case artwork, black }

/// The line before, the line being sung, and the next two.
private struct KaraokeLines: View {
    let engine: PlayerEngine
    let lyrics: TimedLyrics
    let size: CGFloat

    @State private var current: Int?

    private var playing: Bool { engine.isPlaying || engine.state == .loading }

    var body: some View {
        let i = current ?? -1
        VStack(spacing: size * 0.35) {
            line(i - 1, scale: 0.55, opacity: 0.3)
            Group {
                if lyrics.lines.indices.contains(i) {
                    LyricLineView(line: Self.withWords(lyrics.lines[i]), state: playing ? .current : .currentPaused,
                                  playing: playing, clock: clock) { engine.seek(to: lyrics.lines[i].start) }
                } else {
                    // Before the first line: the song's intro.
                    Image(systemName: "ellipsis").font(.system(size: size, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .id(i)
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            line(i + 1, scale: 0.7, opacity: 0.5)
            line(i + 2, scale: 0.6, opacity: 0.3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.5, dampingFraction: 0.9), value: current)
        .task {
            while !Task.isCancelled {
                let index = lyrics.lineIndex(at: clock())
                if index != current { current = index }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    @ViewBuilder private func line(_ index: Int, scale: CGFloat, opacity: Double) -> some View {
        Text(lyrics.lines.indices.contains(index) ? lyrics.lines[index].text : " ")
            .font(.system(size: (size * scale).rounded(), weight: .bold))
            .foregroundStyle(.white.opacity(opacity))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .id("line-\(index)")
    }

    private func clock() -> TimeInterval {
        let t = engine.avPlayer.currentTime().seconds
        return t.isFinite ? t : 0
    }

    /// A line timed only as a whole gets its words timed in proportion to their length, so it
    /// still fills from left to right as it's sung.
    static func withWords(_ line: TimedLyrics.Line) -> TimedLyrics.Line {
        guard line.syllables.isEmpty, line.end > line.start else { return line }
        var words: [String] = []
        var word = ""
        for ch in line.text {
            word.append(ch)
            if ch == " " { words.append(word); word = "" }
        }
        if !word.isEmpty { words.append(word) }
        let total = Double(max(words.reduce(0) { $0 + $1.count }, 1))
        // Sing across most of the line, leaving a breath at the end.
        let span = (line.end - line.start) * 0.9
        var t = line.start
        var out = line
        out.syllables = words.map { w in
            let length = span * Double(w.count) / total
            defer { t += length }
            return TimedLyrics.Syllable(text: w, start: t, end: t + length)
        }
        return out
    }
}

/// Untimed lyrics: big, centred, scrolled by hand.
private struct KaraokePlain: View {
    let text: String
    let size: CGFloat

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: size * 0.3) {
                Text("These lyrics aren't timed, so scroll along.")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                    .padding(.bottom, 10)
                ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: (size * 0.75).rounded(), weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 100)
        }
    }
}
