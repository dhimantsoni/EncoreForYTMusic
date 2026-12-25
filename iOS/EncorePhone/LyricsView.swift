//
//  LyricsView.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import AVFoundation
import PlayerKit
import SwiftUI
import YTMusicKit

/// Lyrics that follow the song. Tap a line to jump to it. The button in the corner adds
/// Latin letters or a translation under each line, or word-by-word timing.
struct LyricsView: View {
    @Environment(AppModel.self) private var model
    let track: Track

    var body: some View {
        Group {
            switch model.lyrics.status(of: track) {
            case .loading: ProgressView().frame(maxHeight: .infinity)
            case .none: ContentUnavailableView("No lyrics for this song", systemImage: "quote.bubble")
            case .failed:
                ContentUnavailableView {
                    Label("Couldn't load the lyrics", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("Try again") { Task { await load() } }.buttonStyle(.bordered)
                }
            case .timed(let lyrics): TimedLines(lyrics: lyrics).id(track.videoId)
            case .plain(let text, let source): PlainLines(text: text, source: source).id(track.videoId)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomTrailing) { options }
        .task(id: "\(track.videoId) \(model.lyrics.isWordByWord)") { await load() }
    }

    private func load() async { await model.lyrics.load(track, duration: model.engine.duration) }

    private var options: some View {
        Menu {
            Picker("Under each line", selection: Binding { model.settings.lyricsExtra } set: { model.settings.setLyrics(extra: $0) }) {
                Text("Original only").tag(LyricsExtra.none)
                Label("Romanized", systemImage: "textformat.abc").tag(LyricsExtra.romanization)
                Label("Translated", systemImage: "translate").tag(LyricsExtra.translation)
            }
            .pickerStyle(.inline)
            Section("Uses Better Lyrics") {
                Toggle("Word by word", systemImage: "text.word.spacing",
                       isOn: Binding { model.settings.wordByWord } set: { model.settings.setLyrics(wordByWord: $0) })
            }
        } label: {
            Image(systemName: "translate").font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.7))
                .frame(width: 38, height: 38).glassEffect(.regular.interactive(), in: .circle)
                .frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel("Lyrics options")
        .padding(.trailing, -3)
    }
}

private struct TimedLines: View {
    @Environment(AppModel.self) private var model
    let source: String?
    /// The song's lines, with an empty one for each long stretch without singing.
    private let lines: [TimedLyrics.Line]
    private let lyrics: TimedLyrics
    @State private var current: Int?
    @State private var extras: [Int: String] = [:]
    /// Someone is reading ahead: every line is sharp and the list stays where they put it.
    @State private var isBrowsing = false
    @State private var isTouching = false

    init(lyrics: TimedLyrics) {
        source = lyrics.source
        var lines: [TimedLyrics.Line] = [], sungUntil = 0.0
        for line in lyrics.lines {
            if !line.isInstrumental, line.start - sungUntil > 5 { lines.append(.init(text: "", start: sungUntil, end: line.start)) }
            lines.append(line)
            sungUntil = max(sungUntil, line.end)
        }
        self.lines = lines
        self.lyrics = TimedLyrics(lines: lines, source: lyrics.source)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        Group {
                            if line.isInstrumental {
                                InterludeDots(line: line, isCurrent: i == current, isPlaying: model.engine.isPlaying, clock: clock)
                            } else {
                                LineView(line: line, extra: extras[i], isCurrent: i == current, dimmed: dimming(i), isPlaying: model.engine.isPlaying,
                                         font: model.settings.lyricsFont, clock: clock) {
                                    isBrowsing = false
                                    model.engine.seek(to: line.start)
                                }
                                .padding(.bottom, 26)
                                .blur(radius: blur(i))
                            }
                        }
                        .id(i)
                    }
                    Credit(source: source)
                }
                .padding(.top, 60)
                .padding(.bottom, 240)
                .animation(.smooth(duration: 0.4), value: isBrowsing)
            }
            // Wider than the list, so blurred letters aren't cut at its sides.
            .scrollClipDisabled()
            .mask(LyricsFade().padding(.horizontal, -32))
            .modifier(LyricsExtras(lines: lines.map(\.text), extra: model.settings.lyricsExtra, result: $extras))
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { isBrowsing = true }
                isTouching = phase == .interacting || phase == .decelerating
            }
            .task(id: "\(isBrowsing) \(isTouching)") {
                guard isBrowsing, !isTouching, (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                isBrowsing = false
                scroll(proxy)
            }
            .onChange(of: current) { if !isBrowsing { scroll(proxy) } }
            // Lines grow when a second line appears under them: stay on the one being sung.
            .onChange(of: extras) { proxy.scrollTo(current ?? 0, anchor: Self.anchor) }
            .task {
                while !Task.isCancelled {
                    let index = lyrics.lineIndex(at: clock())
                    if index != current { withAnimation(.smooth(duration: 0.4)) { current = index } }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
    }

    private static let anchor = UnitPoint(x: 0, y: 0.2)

    private func scroll(_ proxy: ScrollViewProxy) {
        withAnimation(.smooth(duration: 0.6)) { proxy.scrollTo(current ?? 0, anchor: Self.anchor) }
    }

    /// Lines soften and fade with their distance from the one being sung, sooner once sung.
    private func blur(_ i: Int) -> CGFloat {
        let distance = abs(i - (current ?? -1))
        return isBrowsing || distance == 0 ? 0 : min(0.6 + CGFloat(distance) * 0.9, 5)
    }

    private func dimming(_ i: Int) -> Double {
        if isBrowsing { return 0.45 }
        let distance = i - (current ?? -1)
        let steps = distance > 0 ? [0.38, 0.26, 0.17, 0.1] : [0.2, 0.1]
        return steps[min(max(abs(distance) - 1, 0), steps.count - 1)]
    }

    /// The player's own clock: the engine reports time only twice a second.
    private func clock() -> TimeInterval {
        let t = model.engine.avPlayer.currentTime().seconds
        return t.isFinite ? t : 0
    }
}

/// Lyrics melt away under the song's name and well before the progress bar.
private struct LyricsFade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.14), .init(color: .white, location: 0.55),
                               .init(color: .white.opacity(0.35), location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
    }
}

private extension TimedLyrics.Line {
    var isInstrumental: Bool { text.isEmpty || text == "♪" }
}

/// Three dots that fill up until the singing starts again. Takes no room the rest of the time.
private struct InterludeDots: View {
    let line: TimedLyrics.Line
    let isCurrent: Bool
    let isPlaying: Bool
    let clock: () -> TimeInterval

    var body: some View {
        if isCurrent {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !isPlaying)) { _ in
                let progress = (clock() - line.start) / max(line.end - line.start, 0.1)
                HStack(spacing: 9) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().frame(width: 14, height: 14).opacity(0.3 + 0.7 * min(max(progress * 3 - Double(i), 0), 1))
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 34)
            .accessibilityElement()
            .accessibilityLabel("Instrumental")
        } else {
            Color.clear.frame(height: 0)
        }
    }
}

private struct LineView: View {
    let line: TimedLyrics.Line
    let extra: String?
    let isCurrent: Bool
    /// How visible the line is while another one is being sung.
    let dimmed: Double
    let isPlaying: Bool
    let font: Font
    let clock: () -> TimeInterval
    let action: () -> Void

    private var edge: HorizontalAlignment { line.isSecondSinger ? .trailing : .leading }

    var body: some View {
        Button(action: action) {
            VStack(alignment: edge, spacing: 4) {
                words(line.syllables, line.text, font.bold())
                if !line.background.isEmpty { words(line.background, line.backgroundText, .headline) }
                if let extra { Text(extra).font(.body.weight(.medium)).opacity(isCurrent ? 0.8 : dimmed) }
            }
            .multilineTextAlignment(line.isSecondSinger ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: edge, vertical: .center))
            .contentShape(.rect)
        }
        .animation(.easeOut(duration: 0.3), value: isCurrent)
    }

    /// The line being sung lights up word by word when it has word timing.
    @ViewBuilder private func words(_ syllables: [TimedLyrics.Syllable], _ text: String, _ font: Font) -> some View {
        if isCurrent, !syllables.isEmpty {
            TimelineView(.animation(paused: !isPlaying)) { _ in
                WordSweep.text(syllables).font(font).textRenderer(WordSweep(time: clock(), syllables: syllables, sung: 1))
            }
        } else {
            Text(text).font(font).opacity(isCurrent ? 1 : dimmed)
        }
    }
}

private struct PlainLines: View {
    @Environment(AppModel.self) private var model
    let text: String
    let source: String?
    @State private var extras: [Int: String] = [:]

    var body: some View {
        let lines = text.components(separatedBy: "\n")
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.isEmpty ? " " : line).font(model.settings.lyricsFont.bold())
                        if let extra = extras[i] { Text(extra).font(.body.weight(.medium)).opacity(0.7) }
                    }
                }
                Credit(source: source)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 24)
            .padding(.bottom, 40)
        }
        .mask(EdgeFade())
        .modifier(LyricsExtras(lines: lines, extra: model.settings.lyricsExtra, result: $extras))
    }
}

private struct Credit: View {
    let source: String?
    var body: some View {
        if let source { Text(source).font(.caption).foregroundStyle(.white.opacity(0.6)).padding(.top, 12) }
    }
}
