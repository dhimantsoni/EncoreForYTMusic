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

    // One rhythm for every row: an 18 pt margin, small icons at one size, previous and
    // next a step bigger, and the play circle biggest.
    private let margin: CGFloat = 18
    private let icon: CGFloat = 15
    private var width: CGFloat { isArtwork ? 288 : 360 }

    public var body: some View {
        VStack(spacing: 0) {
            // The pin and open buttons share the title bar row with the window buttons.
            topRow
            if isArtwork {
                ArtworkView(track: track, size: width - margin * 2, cornerRadius: 10)
                    .frame(width: width - margin * 2, height: width - margin * 2)
                    .padding(.top, 10)
                    .padding(.bottom, 14)
            }
            song.padding(.top, isArtwork ? 0 : 10)
            if settings.miniPlayerLyrics == .line { lyricLine.padding(.top, 12) }
            progress.padding(.top, 14)
            controls.padding(.top, 6)
            if hasBottomRow { bottomRow.padding(.top, 16) }
            if has(.queue) && showsQueue { queue.padding(.top, 14) }
            if settings.miniPlayerLyrics == .scrolling { scrollingLyrics.padding(.top, 14) }
        }
        .padding(.horizontal, margin)
        .padding(.bottom, margin)
        // Up into the hidden title bar's space (its height would otherwise be added
        // to the window as an empty band at the bottom).
        .padding(.top, -28)
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        // The song's artwork, blurred and drifting, edge to edge, as in Now playing.
        .background { ArtworkBackdrop(track: track).ignoresSafeArea() }
        .foregroundStyle(.white)
        .contextMenu { MiniPlayerChoices(settings: settings) }
        .themed(model.themes.theme)
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: settings.miniPlayerButtons)
        .animation(.easeOut(duration: 0.2), value: settings.miniPlayerLyrics)
        .animation(.easeOut(duration: 0.2), value: showsQueue)
        .task(id: "\(track?.videoId ?? "")-\(settings.miniPlayerLyrics.rawValue)") {
            // The lyric line needs the lyrics loaded (the panel loads them otherwise).
            guard settings.miniPlayerLyrics == .line, let track else { return }
            await model.lyrics.load(track, duration: engine.duration)
        }
    }

    private func iconButton(_ symbol: String, on: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        CapsuleButton(symbol: symbol, size: icon, tint: on ? accent : .white.opacity(0.75), help: help, action: action)
            .frame(width: 26, height: 26)
    }

    // MARK: Rows

    private var topRow: some View {
        HStack(spacing: 14) {
            Spacer()
            if has(.pin) {
                CapsuleButton(symbol: settings.miniPlayerOnTop ? "pin.fill" : "pin", size: 12,
                              tint: settings.miniPlayerOnTop ? accent : .white.opacity(0.6),
                              help: settings.miniPlayerOnTop ? "Stop staying on top" : "Stay on top") {
                    settings.miniPlayerOnTop.toggle()
                }
            }
            if has(.openMain) {
                CapsuleButton(symbol: "macwindow", size: 12, tint: .white.opacity(0.6), help: "Open the main window") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
            }
        }
        .frame(height: 28)
    }

    /// Artwork (compact), the names, then the heart and ⋯ (which has Dislike).
    private var song: some View {
        HStack(spacing: 12) {
            if !isArtwork { ArtworkView(track: track, size: 56, cornerRadius: 8) }
            VStack(alignment: .leading, spacing: 2) {
                FadingText(track?.title ?? "Not playing").themeFont(15, .semibold)
                FadingText(track?.artistLine ?? " ").themeFont(13)
                    .foregroundStyle(.white.opacity(0.65))
            }
            if let track {
                HStack(spacing: 4) {
                    if has(.like), model.isSignedIn {
                        HeartButton(track: track, edits: model.edits, size: icon).frame(width: 26, height: 26)
                    }
                    if has(.more) {
                        Menu { PlayingSongMenuItems(track: track, engine: engine, model: model) } label: {
                            Image(systemName: "ellipsis").font(.system(size: icon, weight: .medium))
                                .frame(width: 26, height: 26)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .foregroundStyle(.white.opacity(0.75))
                        .help("More")
                    }
                }
            }
        }
    }

    /// The line being sung, with the next one under it, smaller.
    @ViewBuilder private var lyricLine: some View {
        if let track, case .timed(let lyrics) = model.lyrics.status(for: track.videoId) {
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let i = lyrics.lineIndex(at: engine.currentTime)
                let line = i.map { lyrics.lines[$0].text } ?? ""
                let next = lyrics.lines.indices.contains((i ?? -1) + 1) ? lyrics.lines[(i ?? -1) + 1].text : ""
                VStack(spacing: 3) {
                    Text(line.isEmpty ? "♪" : line).themeFont(14, .semibold)
                    Text(next.isEmpty ? " " : next).themeFont(12).foregroundStyle(.white.opacity(0.6))
                }
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.25), value: i)
            }
        }
    }

    /// The bar across the full width, the times under its ends.
    private var progress: some View {
        VStack(spacing: 5) {
            ProgressBar(fraction: fraction, thick: dragFraction != nil,
                        onDrag: { if engine.duration != nil { dragFraction = $0 } },
                        onEnd: {
                            if let f = dragFraction, let d = engine.duration { engine.seek(to: f * d) }
                            dragFraction = nil
                        })
                .disabled(track == nil)
            HStack {
                Text(ProgressBar.format(fraction * (engine.duration ?? 0)))
                Spacer()
                Text("\u{2013}" + ProgressBar.format(max((engine.duration ?? 0) * (1 - fraction), 0)))
            }
            .themeFont(11).monospacedDigit()
            .foregroundStyle(.white.opacity(0.65))
        }
    }

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        guard let d = engine.duration, d > 0 else { return 0 }
        return min(max(engine.currentTime / d, 0), 1)
    }

    /// Five evenly spread slots; shuffle and repeat keep theirs when hidden, so the
    /// middle three never move.
    private var controls: some View {
        HStack(spacing: 0) {
            slot {
                if has(.shuffle) {
                    iconButton("shuffle", on: engine.isShuffled, help: engine.isShuffled ? "Turn off shuffle" : "Shuffle") {
                        engine.toggleShuffle()
                    }
                }
            }
            slot { CapsuleButton(symbol: "backward.fill", size: 21, help: "Previous") { engine.previous() } }
            slot {
                Button { engine.togglePlayPause() } label: {
                    Image(systemName: engine.isPlaying || engine.state == .loading ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(.white))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(engine.isPlaying ? "Pause" : "Play")
            }
            slot {
                CapsuleButton(symbol: "forward.fill", size: 21, help: "Next") { engine.next() }
                    .disabled(!engine.hasNext)
            }
            slot {
                if has(.repeatMode) {
                    iconButton(engine.repeatMode == .one ? "repeat.1" : "repeat", on: engine.repeatMode != .off, help: "Repeat") {
                        engine.repeatMode = switch engine.repeatMode { case .off: .all; case .all: .one; case .one: .off }
                    }
                }
            }
        }
        .padding(.horizontal, isArtwork ? 0 : 24)
        .disabled(track == nil)
    }

    private func slot(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(maxWidth: .infinity)
    }

    private var hasBottomRow: Bool { has(.volume) || has(.lyrics) || has(.queue) || has(.airplay) }

    /// Volume, then lyrics, Playing next and AirPlay.
    private var bottomRow: some View {
        HStack(spacing: 10) {
            if has(.volume) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(.white.opacity(0.65))
                Slider(value: Binding(get: { VolumeControl(engine: engine).value },
                                      set: { VolumeControl(engine: engine).value = $0 }), in: 0...1)
                    .controlSize(.mini)
                    .tint(.white)
                    .help("Volume")
            } else {
                Spacer()
            }
            HStack(spacing: 6) {
                if has(.lyrics) {
                    // Off → current line → scrolling lyrics.
                    iconButton("quote.bubble", on: settings.miniPlayerLyrics != .off,
                               help: "Lyrics: \(settings.miniPlayerLyrics.title)") {
                        let all = MiniPlayerLyrics.allCases
                        settings.miniPlayerLyrics = all[(all.firstIndex(of: settings.miniPlayerLyrics)! + 1) % all.count]
                    }
                }
                if has(.queue) {
                    iconButton("list.bullet", on: showsQueue, help: showsQueue ? "Hide playing next" : "Playing next") {
                        showsQueue.toggle()
                    }
                }
                if has(.airplay) {
                    AirPlayButton(player: engine.avPlayer).frame(width: 20, height: 20).frame(width: 26, height: 26)
                        .help("AirPlay")
                }
            }
            .padding(.leading, has(.volume) ? 6 : 0)
        }
    }

    /// The next few songs; click one to play it.
    private var queue: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Playing next").themeFont(11, .semibold).foregroundStyle(.white.opacity(0.65))
            let upcoming = Array(engine.queue.dropFirst((engine.currentIndex ?? -1) + 1).prefix(5))
            if upcoming.isEmpty {
                Text("Nothing queued").themeFont(12).foregroundStyle(.white.opacity(0.65))
            }
            ForEach(upcoming) { entry in
                Button { engine.skip(to: entry.id) } label: {
                    HStack(spacing: 10) {
                        ArtworkView(track: entry.track, size: 30, cornerRadius: 5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.track.title).themeFont(12, .medium).lineLimit(1)
                            Text(entry.track.artistLine).themeFont(11).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .clipped()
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
