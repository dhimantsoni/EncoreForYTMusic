//
//  DockedPlayerBar.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// The player as a full-width bar along the page's bottom or top edge (Settings → Layout →
/// Player bar → Docked). The song on the left; transport over a progress row with both
/// times in the middle; lyrics, queue, AirPlay and volume on the right. It spans the page
/// only, never the sidebar.
struct DockedPlayerBar: View {
    let engine: PlayerEngine
    @Binding var isLyricsOpen: Bool
    @Binding var isQueueOpen: Bool
    let onExpand: () -> Void
    let onPanel: (Bool) -> Void
    var edits: LibraryEdits?
    var model: AppModel?
    let accent: Color

    @State private var dragFraction: Double?

    /// Sizes for Small, Regular and Large.
    private struct Metrics {
        var height: CGFloat, artwork: CGFloat, title: CGFloat, subtitle: CGFloat
        var play: CGFloat, button: CGFloat, padding: CGFloat, volume: CGFloat
    }

    static func height(_ size: PlayerBarSize) -> CGFloat { metrics(size).height }

    private var m: Metrics { Self.metrics(model?.settings.playerBarSize ?? .regular) }

    private static func metrics(_ size: PlayerBarSize) -> Metrics {
        switch size {
        case .small: Metrics(height: 56, artwork: 36, title: 12, subtitle: 11, play: 28, button: 14, padding: 14, volume: 60)
        case .regular: Metrics(height: 68, artwork: 44, title: 13, subtitle: 12, play: 32, button: 16, padding: 18, volume: 80)
        case .large: Metrics(height: 84, artwork: 56, title: 15, subtitle: 13, play: 38, button: 18, padding: 22, volume: 96)
        }
    }

    private var position: PlayerBarPosition { model?.settings.playerBarPosition ?? .bottom }
    private var track: Track? { engine.currentTrack }

    var body: some View {
        HStack(spacing: 20) {
            // The song keeps room for about 18 characters of its name; in a narrow window the
            // progress bar gets shorter first.
            song
                .frame(minWidth: m.artwork + 10 + 150 + m.button + 10, maxWidth: .infinity, alignment: .leading)
            controls
                .frame(minWidth: 260, idealWidth: 460, maxWidth: 520)
            trailing
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, m.padding)
        // At the top, the window's Back button sits at the bar's left edge; with the sidebar
        // hidden, the close/minimize/zoom buttons and the sidebar button sit there too.
        .padding(.leading, position == .top ? (model?.isSidebarHidden == true ? 44 + 112 : 44) : 0)
        .frame(height: m.height)
        .frame(maxWidth: .infinity)
        .background {
            // Its empty space drags the window, as the title bar it replaces did.
            Rectangle().fill(.bar).gesture(WindowDragGesture())
        }
        .overlay(alignment: position == .top ? .bottom : .top) { Divider() }
    }

    // MARK: Left

    private var song: some View {
        HStack(spacing: 10) {
            ExpandableArtwork(track: track, size: m.artwork, click: artworkClick) { perform(artworkClick) }
            // As wide as the names (so the heart sits right after them), fading past 260 pt.
            ViewThatFits(in: .horizontal) {
                names.fixedSize(horizontal: true, vertical: false)
                names.frame(maxWidth: 260, alignment: .leading)
            }
            .layoutPriority(-1)
            if let edits, track != nil {
                HeartButton(track: track, edits: edits, size: m.button - 3)
                    .task(id: track?.videoId) { if let track { await edits.lookUpLike(track) } }
            }
        }
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            FadingText(track?.title ?? "Not playing")
                .themeFont(m.title, .semibold)
                .contentShape(Rectangle())
                .onTapGesture { perform(titleClick) }
            FadingText(subtitle)
                .themeFont(m.subtitle)
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        }
    }

    private var subtitle: String {
        guard let track else { return " " }
        if case .failed = engine.state { return "Couldn't play this song" }
        return track.artistLine
    }

    // MARK: Middle

    private var controls: some View {
        VStack(spacing: m.height > 60 ? 5 : 2) {
            HStack(spacing: m.button + 6) {
                CapsuleButton(symbol: "shuffle", size: m.button - 3, tint: engine.isShuffled ? accent : .secondary,
                              help: engine.isShuffled ? "Turn off shuffle" : "Shuffle") { engine.toggleShuffle() }
                CapsuleButton(symbol: "backward.fill", size: m.button, help: "Previous") { engine.previous() }
                Button { engine.togglePlayPause() } label: {
                    Image(systemName: engine.isPlaying || engine.state == .loading ? "pause.fill" : "play.fill")
                        .font(.system(size: m.play * 0.42, weight: .bold))
                        .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                        .frame(width: m.play, height: m.play)
                        .background(Circle().fill(.primary))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(engine.isPlaying ? "Pause" : "Play")
                CapsuleButton(symbol: "forward.fill", size: m.button, help: "Next") { engine.next() }
                    .disabled(!engine.hasNext)
                CapsuleButton(symbol: engine.repeatMode == .one ? "repeat.1" : "repeat", size: m.button - 3,
                              tint: engine.repeatMode == .off ? .secondary : accent, help: "Repeat") {
                    engine.repeatMode = switch engine.repeatMode { case .off: .all; case .all: .one; case .one: .off }
                }
            }
            .disabled(track == nil)
            HStack(spacing: 8) {
                Text(ProgressBar.format(fraction * (engine.duration ?? 0)))
                    .frame(width: 40, alignment: .trailing)
                Group {
                    if let peaks {
                        WaveformBar(peaks: peaks, fraction: fraction, live: liveFraction, onDrag: drag, onEnd: endDrag)
                    } else {
                        ProgressBar(fraction: fraction, thick: dragFraction != nil, onDrag: drag, onEnd: endDrag)
                    }
                }
                .disabled(track == nil)
                Text("\u{2013}" + ProgressBar.format(max((engine.duration ?? 0) * (1 - fraction), 0)))
                    .frame(width: 40, alignment: .leading)
            }
            .themeFont(11).monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .task(id: "\(model?.settings.progressStyle.rawValue ?? "")-\(track?.videoId ?? "")") {
            guard model?.settings.progressStyle == .waveform, let id = track?.videoId else { return }
            await WaveformStore.shared.load(id, streams: engine.streams)
        }
    }

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        guard let d = engine.duration, d > 0 else { return 0 }
        return min(max(engine.currentTime / d, 0), 1)
    }

    private var peaks: [Float]? {
        guard model?.settings.progressStyle == .waveform, let id = track?.videoId else { return nil }
        return WaveformStore.shared.peaks[id]
    }

    /// The exact position while playing and not dragging (for the waveform's smooth fill).
    private var liveFraction: (() -> Double)? {
        guard engine.isPlaying, dragFraction == nil, let d = engine.duration, d > 0 else { return nil }
        let player = engine.avPlayer
        return { min(max(player.currentTime().seconds / d, 0), 1) }
    }

    private func drag(_ f: Double) { if engine.duration != nil { dragFraction = f } }

    private func endDrag() {
        if let f = dragFraction, let d = engine.duration { engine.seek(to: f * d) }
        dragFraction = nil
    }

    // MARK: Right

    private var trailing: some View {
        HStack(spacing: m.button - 2) {
            CapsuleButton(symbol: "quote.bubble", size: m.button, tint: isLyricsOpen ? accent : .secondary,
                          help: isLyricsOpen ? "Hide lyrics" : "Lyrics") { onPanel(true) }
            CapsuleButton(symbol: "list.bullet", size: m.button, tint: isQueueOpen ? accent : .secondary,
                          help: isQueueOpen ? "Hide queue" : "Playing next") { onPanel(false) }
            AirPlayButton(player: engine.avPlayer)
                .frame(width: m.button + 4, height: m.button + 4)
                .help("AirPlay")
            if let model { SleepTimerBadge(timer: model.sleepTimer, size: m.button - 4) }
            HStack(spacing: 6) {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: m.button - 4))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { VolumeControl(engine: engine).value },
                                      set: { VolumeControl(engine: engine).value = $0 }), in: 0...1)
                    .controlSize(.mini)
                    .frame(width: m.volume)
                    .help("Volume")
            }
            Menu {
                if let track { PlayingSongMenuItems(track: track, engine: engine, model: model) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: m.button, weight: .medium))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
            .disabled(track == nil)
        }
        .foregroundStyle(.secondary)
    }

    // MARK: Clicks

    private var artworkClick: PlayerBarClick { model?.settings.artworkClick ?? .nowPlaying }
    private var titleClick: PlayerBarClick { model?.settings.titleClick ?? .album }

    private func perform(_ click: PlayerBarClick) {
        guard let track else { return }
        switch click {
        case .nowPlaying: onExpand()
        case .album: if let id = track.album?.id { model?.open(.album(id)) }
        case .artist: if let id = track.artists.first?.id { model?.open(.artist(id)) }
        case .nothing: break
        }
    }
}
