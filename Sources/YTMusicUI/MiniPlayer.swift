//
//  MiniPlayer.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// The mini player window (Window → Mini player, ⇧⌘M). Previous, play and next always
/// show; everything else is chosen in Settings → Layout → Mini player, or by right-clicking
/// it. Compact is wide and short; Artwork puts large artwork on top.
public struct MiniPlayerView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var dragFraction: Double?
    @State private var showsQueue = false

    public init(model: AppModel) { self.model = model }

    private var engine: PlayerEngine { model.engine }
    private var settings: AppSettings { model.settings }
    private var track: Track? { engine.currentTrack }
    private func has(_ button: MiniPlayerButton) -> Bool { settings.miniPlayerButtons.contains(button) }
    private var isArtwork: Bool { settings.miniPlayerStyle == .artwork }
    private var accent: Color { model.themes.theme.accent(artwork: nil, dark: true) }

    public var body: some View {
        VStack(spacing: 12) {
            // The pin and open buttons share the title bar row with the window buttons.
            topRow
            if isArtwork {
                ArtworkView(track: track, size: 256, cornerRadius: 10)
                    .frame(width: 256, height: 256)
            }
            song
            if settings.miniPlayerLyrics == .line { lyricLine }
            progress
            controls
            if has(.volume) || has(.airplay) || has(.queue) { bottomRow }
            if has(.queue) && showsQueue { queue }
            if settings.miniPlayerLyrics == .scrolling { scrollingLyrics }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        // Up into the hidden title bar's space (its height would otherwise be added
        // to the window as an empty band at the bottom).
        .padding(.top, -28)
        .frame(width: isArtwork ? 288 : 360)
        .fixedSize(horizontal: false, vertical: true)
        // The song's artwork, blurred and drifting, edge to edge, as in Now playing.
        .background { ArtworkBackdrop(track: track).ignoresSafeArea() }
        .contextMenu { MiniPlayerChoices(settings: settings) }
        .themed(model.themes.theme)
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: settings.miniPlayerButtons)
        .animation(.easeOut(duration: 0.2), value: showsQueue)
        .task(id: track?.videoId) {
            // The lyric line needs the lyrics loaded (the panel loads them otherwise).
            guard settings.miniPlayerLyrics == .line, let track else { return }
            await model.lyrics.load(track, duration: engine.duration)
        }
    }

    // MARK: Rows

    private var topRow: some View {
        HStack(spacing: 14) {
            Spacer()
            if has(.pin) {
                CapsuleButton(symbol: settings.miniPlayerOnTop ? "pin.fill" : "pin", size: 13,
                              tint: settings.miniPlayerOnTop ? accent : .secondary,
                              help: settings.miniPlayerOnTop ? "Stop staying on top" : "Stay on top") {
                    settings.miniPlayerOnTop.toggle()
                }
            }
            if has(.openMain) {
                CapsuleButton(symbol: "macwindow", size: 13, tint: .secondary, help: "Open the main window") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
            }
        }
        .frame(height: 30)
        .padding(.top, 1)
    }

    private var song: some View {
        HStack(spacing: 12) {
            if !isArtwork { ArtworkView(track: track, size: 52, cornerRadius: 7) }
            VStack(alignment: .leading, spacing: 2) {
                FadingText(track?.title ?? "Not playing").themeFont(14, .semibold)
                FadingText(track?.artistLine ?? " ").themeFont(12)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 0)
            if let track {
                if has(.dislike), model.isSignedIn {
                    let disliked = model.edits.isDisliked(track)
                    CapsuleButton(symbol: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown", size: 14,
                                  tint: disliked ? accent : .secondary, help: disliked ? "Undo dislike" : "Dislike") {
                        model.toggleDislike(track)
                    }
                }
                if has(.like), model.isSignedIn { HeartButton(track: track, edits: model.edits, size: 14) }
                if has(.more) {
                    Menu { PlayingSongMenuItems(track: track, engine: engine, model: model) } label: {
                        Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium))
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .foregroundStyle(.secondary)
                    .help("More")
                }
            }
        }
    }

    /// The line being sung, with the next one under it, smaller.
    @ViewBuilder private var lyricLine: some View {
        if let track, case .timed(let lyrics) = model.lyrics.status(for: track.videoId) {
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let i = lyrics.lineIndex(at: engine.currentTime)
                let line = i.map { lyrics.lines[$0].text } ?? "♪"
                let next = lyrics.lines.indices.contains((i ?? -1) + 1) ? lyrics.lines[(i ?? -1) + 1].text : ""
                VStack(spacing: 3) {
                    Text(line.isEmpty ? "♪" : line).themeFont(14, .semibold)
                    if !next.isEmpty {
                        Text(next).themeFont(11).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.25), value: i)
            }
        }
    }

    private var progress: some View {
        HStack(spacing: 8) {
            // Times sit flush with the edges, lined up with the artwork and buttons.
            Text(ProgressBar.format(fraction * (engine.duration ?? 0)))
                .frame(width: 36, alignment: .leading)
            ProgressBar(fraction: fraction, thick: dragFraction != nil,
                        onDrag: { if engine.duration != nil { dragFraction = $0 } },
                        onEnd: {
                            if let f = dragFraction, let d = engine.duration { engine.seek(to: f * d) }
                            dragFraction = nil
                        })
                .disabled(track == nil)
            Text("\u{2013}" + ProgressBar.format(max((engine.duration ?? 0) * (1 - fraction), 0)))
                .frame(width: 36, alignment: .trailing)
        }
        .themeFont(11).monospacedDigit()
        .foregroundStyle(.white.opacity(0.7))
    }

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        guard let d = engine.duration, d > 0 else { return 0 }
        return min(max(engine.currentTime / d, 0), 1)
    }

    private var controls: some View {
        HStack(spacing: 22) {
            if has(.shuffle) {
                CapsuleButton(symbol: "shuffle", size: 13, tint: engine.isShuffled ? accent : .secondary,
                              help: engine.isShuffled ? "Turn off shuffle" : "Shuffle") { engine.toggleShuffle() }
            }
            CapsuleButton(symbol: "backward.fill", size: 17, help: "Previous") { engine.previous() }
            Button { engine.togglePlayPause() } label: {
                Image(systemName: engine.isPlaying || engine.state == .loading ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.white))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(engine.isPlaying ? "Pause" : "Play")
            CapsuleButton(symbol: "forward.fill", size: 17, help: "Next") { engine.next() }
                .disabled(!engine.hasNext)
            if has(.repeatMode) {
                CapsuleButton(symbol: engine.repeatMode == .one ? "repeat.1" : "repeat", size: 13,
                              tint: engine.repeatMode == .off ? .secondary : accent, help: "Repeat") {
                    engine.repeatMode = switch engine.repeatMode { case .off: .all; case .all: .one; case .one: .off }
                }
            }
        }
        .disabled(track == nil)
    }

    private var bottomRow: some View {
        HStack(spacing: 12) {
            if has(.volume) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                Slider(value: Binding(get: { VolumeControl(engine: engine).value },
                                      set: { VolumeControl(engine: engine).value = $0 }), in: 0...1)
                    .controlSize(.mini)
                    .help("Volume")
            } else {
                Spacer()
            }
            if has(.airplay) {
                AirPlayButton(player: engine.avPlayer).frame(width: 18, height: 18).help("AirPlay")
            }
            if has(.queue) {
                CapsuleButton(symbol: "list.bullet", size: 14, tint: showsQueue ? accent : .secondary,
                              help: showsQueue ? "Hide playing next" : "Playing next") { showsQueue.toggle() }
            }
        }
    }

    /// The next few songs; click one to play it.
    private var queue: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Playing next").themeFont(11, .semibold).foregroundStyle(.secondary)
                .padding(.bottom, 4)
            let upcoming = Array(engine.queue.dropFirst((engine.currentIndex ?? -1) + 1).prefix(5))
            if upcoming.isEmpty {
                Text("Nothing queued").themeFont(12).foregroundStyle(.secondary)
            }
            ForEach(upcoming) { entry in
                Button { engine.skip(to: entry.id) } label: {
                    HStack(spacing: 8) {
                        ArtworkView(track: entry.track, size: 26, cornerRadius: 4)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(entry.track.title).themeFont(12).lineLimit(1)
                            Text(entry.track.artistLine).themeFont(11).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
        .overlay(alignment: .top) { Divider() }
    }

    private var scrollingLyrics: some View {
        LyricsPanel(engine: engine, store: model.lyrics)
            .environment(\.lyricsSize, 17)
            .environment(\.lyricsLook, settings.lyricsLook)
            // The panel keeps room above the first line so it can sit near the middle;
            // pulled up here so the lyrics start right under the controls.
            .padding(.top, -90)
            // The panel's own side margin, taken back so lines start at the same edge.
            .padding(.horizontal, -12)
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The mini player's choices, for its right-click menu.
struct MiniPlayerChoices: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Picker("Style", selection: $settings.miniPlayerStyle) {
            Text("Compact").tag(MiniPlayerStyle.compact)
            Text("Artwork").tag(MiniPlayerStyle.artwork)
        }
        Picker("Lyrics", selection: $settings.miniPlayerLyrics) {
            ForEach(MiniPlayerLyrics.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Divider()
        ForEach(MiniPlayerButton.allCases, id: \.self) { button in
            Toggle(button.title, isOn: binding(button))
        }
    }

    private func binding(_ button: MiniPlayerButton) -> Binding<Bool> {
        Binding(get: { settings.miniPlayerButtons.contains(button) },
                set: { on in if on { settings.miniPlayerButtons.insert(button) } else { settings.miniPlayerButtons.remove(button) } })
    }
}

/// The same choices as checkboxes, for Settings → Layout.
struct MiniPlayerButtonToggles: View {
    @Bindable var settings: AppSettings

    var body: some View {
        LabeledContent("Buttons") {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                      alignment: .leading, spacing: 6) {
                ForEach(MiniPlayerButton.allCases, id: \.self) { button in
                    Toggle(button.title, isOn: Binding(
                        get: { settings.miniPlayerButtons.contains(button) },
                        set: { on in
                            if on { settings.miniPlayerButtons.insert(button) } else { settings.miniPlayerButtons.remove(button) }
                        }))
                    .toggleStyle(.checkbox)
                }
            }
        }
    }
}
