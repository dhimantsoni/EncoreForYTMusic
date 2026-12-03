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

/// Fetches and caches lyrics per song (including "this song has none").
@MainActor @Observable
public final class LyricsStore {
    public enum Status: Equatable {
        case loading
        case none
        case loaded(Lyrics)
    }

    @ObservationIgnored private let ytmusic: YTMusic
    private var cache: [String: Status] = [:]

    public init(ytmusic: YTMusic) { self.ytmusic = ytmusic }

    public func status(for videoId: String) -> Status { cache[videoId] ?? .loading }

    public func load(_ videoId: String) async {
        if let known = cache[videoId], known != .loading { return }
        cache[videoId] = .loading
        do {
            let queue = try await ytmusic.watchQueue(videoId: videoId)
            guard let browseId = queue.lyricsBrowseId, let lyrics = try await ytmusic.lyrics(browseId: browseId)
            else { cache[videoId] = Status.none; return }
            cache[videoId] = .loaded(lyrics)
        } catch {
            // Leave it unknown so the next open tries again.
            cache[videoId] = nil
        }
    }
}

/// The lyrics panel (DESIGN.md → Lyrics). Every line the same large bold size; only the
/// line being sung is sharp and bright, the rest are dimmed and blurred. The list scrolls
/// so the current line sits just above the middle. Click a line to jump to it. Hovering the
/// panel lifts the blur so you can read ahead.
struct LyricsPanel: View {
    let engine: PlayerEngine
    let store: LyricsStore

    var body: some View {
        Group {
            if let track = engine.currentTrack {
                switch store.status(for: track.videoId) {
                case .loading:
                    Color.clear
                case .none:
                    Text("No lyrics for this song")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                case .loaded(let lyrics):
                    if lyrics.isTimed {
                        TimedLyricsView(engine: engine, lyrics: lyrics)
                    } else {
                        PlainLyricsView(lyrics: lyrics)
                    }
                }
            }
        }
        .task(id: engine.currentTrack?.videoId) {
            guard let id = engine.currentTrack?.videoId else { return }
            await store.load(id)
        }
    }
}

// MARK: - Timed

private struct TimedLyricsView: View {
    let engine: PlayerEngine
    let lyrics: Lyrics

    @State private var current: Int?
    @State private var hoveringPanel = false

    private var playing: Bool { engine.isPlaying || engine.state == .loading }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        LyricLineView(text: line.text, state: lineState(index)) {
                            engine.seek(to: line.start)
                        }
                        .id(index)
                    }
                    if let source = lyrics.source {
                        Text(source)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 24)
                            .padding(.horizontal, 12)
                    }
                }
                // Room to scroll the first and last lines to the reading position.
                .padding(.vertical, 320)
            }
            .mask(EdgeFade())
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
    let lyrics: Lyrics
    @Environment(\.lyricsSize) private var lyricsSize

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lyrics.text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: lyricsSize, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let source = lyrics.source {
                    Text(source)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                        .padding(.horizontal, 12)
                }
            }
            .padding(.vertical, 120)
        }
        .mask(EdgeFade())
    }
}

// MARK: - Pieces

struct LyricLineView: View {
    enum State { case current, currentPaused, other, readable }
    @Environment(\.lyricsSize) private var lyricsSize

    let text: String
    let state: State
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

    private var blur: CGFloat { state == .other ? 2.5 : 0 }

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: lyricsSize, weight: .bold))
                .foregroundStyle(.white.opacity(opacity))
                .blur(radius: blur)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.35), value: state)
        .animation(.easeOut(duration: 0.12), value: hovering)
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
