//
//  MiniPlayerCapsule.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AVKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// The floating capsule player (see DESIGN.md → Capsule layout / Progress / Accent).
///
/// Transport on the left, artwork + title + progress hairline in the middle, and
/// more / lyrics / queue / AirPlay / volume on the right. Clicking the artwork calls
/// `onExpand` (the full now-playing view); the rest of the capsule doesn't.
public struct MiniPlayerCapsule: View {
    @Environment(\.theme) private var theme
    let engine: PlayerEngine
    @Binding var isLyricsOpen: Bool
    @Binding var isQueueOpen: Bool
    var onExpand: () -> Void
    /// Opens (or closes) Lyrics (`true`) or Playing next (`false`) in the now-playing view.
    var onPanel: (Bool) -> Void
    /// Likes (the heart after the title); nil hides the heart.
    var edits: LibraryEdits?
    /// For the "…" menu's Add to playlist, Dislike and Go to; nil leaves Start radio and the link.
    var model: AppModel?

    @Environment(\.colorScheme) private var colorScheme
    @State private var artworkAccent: NSColor?

    public init(engine: PlayerEngine, isLyricsOpen: Binding<Bool>, isQueueOpen: Binding<Bool>,
                onExpand: @escaping () -> Void = {}, onPanel: @escaping (Bool) -> Void = { _ in },
                edits: LibraryEdits? = nil, model: AppModel? = nil) {
        self.edits = edits
        self.model = model
        self.engine = engine
        _isLyricsOpen = isLyricsOpen
        _isQueueOpen = isQueueOpen
        self.onExpand = onExpand
        self.onPanel = onPanel
    }

    private var accent: Color {
        theme.accent(artwork: artworkAccent, dark: colorScheme == .dark)
    }

    private var position: PlayerBarPosition { model?.settings.playerBarPosition ?? .floating }
    private var scale: CGFloat { model?.settings.playerBarSize.scale ?? 1 }

    public var body: some View {
        let controls = HStack(spacing: 0) {
            transport
            // One fixed width for every song; long titles fade out inside it. Fixed gaps
            // on both sides, so the capsule is exactly as wide as its contents.
            nowPlaying
                .frame(width: 340)
                .padding(.horizontal, 17)
            trailingControls
        }
        .padding(.leading, 15)
        .padding(.trailing, 17)
        .frame(height: 58)
        .fixedSize(horizontal: true, vertical: false)
        Group {
            if position == .floating {
                controls
                    .modifier(CapsuleGlass())
                    .scaleEffect(scale, anchor: .bottom)
            } else {
                DockedPlayerBar(engine: engine, isLyricsOpen: $isLyricsOpen, isQueueOpen: $isQueueOpen,
                                onExpand: onExpand, onPanel: onPanel, edits: edits, model: model, accent: accent)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: artworkAccent)
        .task(id: engine.currentTrack?.videoId) {
            guard let track = engine.currentTrack else { artworkAccent = nil; return }
            artworkAccent = await ArtworkLoader.shared.accent(for: track)
        }
    }

    // MARK: Left

    private var transport: some View {
        HStack(spacing: 10) {
            CapsuleButton(symbol: "shuffle", size: 12, tint: engine.isShuffled ? accent : .secondary,
                          help: engine.isShuffled ? "Turn off shuffle" : "Shuffle") {
                engine.toggleShuffle()
            }
            CapsuleButton(symbol: "backward.fill", size: 15, help: "Previous") { engine.previous() }
            CapsuleButton(symbol: engine.isPlaying || engine.state == .loading ? "pause.fill" : "play.fill",
                          size: 19, help: engine.isPlaying ? "Pause" : "Play") { engine.togglePlayPause() }
                .frame(width: 20)
            CapsuleButton(symbol: "forward.fill", size: 15, help: "Next") { engine.next() }
                .disabled(!engine.hasNext)
            CapsuleButton(symbol: engine.repeatMode == .one ? "repeat.1" : "repeat", size: 12,
                          tint: engine.repeatMode == .off ? .secondary : accent, help: repeatHelp) {
                engine.repeatMode = switch engine.repeatMode { case .off: .all; case .all: .one; case .one: .off }
            }
        }
        .disabled(engine.currentTrack == nil)
    }

    private var repeatHelp: String {
        switch engine.repeatMode {
        case .off: "Repeat"
        case .all: "Repeat one"
        case .one: "Turn off repeat"
        }
    }

    // MARK: Middle

    private var nowPlaying: some View {
        NowPlayingBlock(engine: engine, edits: edits, model: model, onExpand: onExpand)
    }

    // MARK: Right

    private var trailingControls: some View {
        HStack(spacing: 13) {
            CapsuleButton(symbol: "quote.bubble", size: 16, tint: isLyricsOpen ? accent : .primary,
                          help: isLyricsOpen ? "Hide lyrics" : "Lyrics") { onPanel(true) }
            CapsuleButton(symbol: "list.bullet", size: 16, tint: isQueueOpen ? accent : .primary,
                          help: isQueueOpen ? "Hide queue" : "Playing next") { onPanel(false) }
            AirPlayButton(player: engine.avPlayer)
                .frame(width: 20, height: 20)
                .help("AirPlay")
            VolumeButton(engine: engine)
        }
    }
}

// MARK: - Pieces

/// An SF Symbol button with the capsule's press and hover feel.
struct CapsuleButton: View {
    let symbol: String
    var size: CGFloat
    var tint: Color = .primary
    var help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .themeFont(size, .medium)
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(CapsuleButtonStyle())
        .help(help)
    }
}

struct CapsuleButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 18, minHeight: 22)
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.55 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.9 : (hovering && isEnabled ? 1.06 : 1))
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// One line of text that fades out at the trailing edge instead of ending in "…".
///
/// It never asks for more width than it's given (min width 0), so a long title can't
/// stretch its container; it clips, and fades the last 28pt only when it overflows.
struct FadingText: View {
    let text: String
    init(_ text: String) { self.text = text }

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0

    private var overflows: Bool { textWidth > boxWidth + 0.5 }

    var body: some View {
        Text(text)
            .lineLimit(1)
            .fixedSize()
            .background(WidthReader { textWidth = $0 })
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .background(WidthReader { boxWidth = $0 })
            .clipped()
            .mask {
                if overflows, boxWidth > 0 {
                    LinearGradient(stops: [.init(color: .black, location: 0),
                                           .init(color: .black, location: max(0, (boxWidth - 28) / boxWidth)),
                                           .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                } else {
                    Color.black
                }
            }
    }
}

/// Reports the width of the view it's attached to as a background.
private struct WidthReader: View {
    let onChange: (CGFloat) -> Void
    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { onChange(g.size.width) }
                .onChange(of: g.size.width) { _, w in onChange(w) }
        }
    }
}

/// The capsule's artwork. On hover it grows slightly with a soft shadow, darkens and
/// shows the expand arrows (as Apple Music); clicking opens the now-playing view.
struct ExpandableArtwork: View {
    let track: Track?
    var size: CGFloat = 32
    var click: PlayerBarClick = .nowPlaying
    let action: () -> Void
    @State private var hovering = false

    private var active: Bool { hovering && track != nil && click != .nothing }

    private var symbol: String {
        click == .nowPlaying ? "arrow.up.left.and.arrow.down.right" : "arrow.up.right"
    }

    var body: some View {
        Button(action: action) {
            ArtworkView(track: track, size: size, cornerRadius: size / 8)
                .overlay {
                    ZStack {
                        RoundedRectangle(cornerRadius: size / 8, style: .continuous).fill(.black.opacity(0.38))
                        Image(systemName: symbol)
                            .themeFont(13, .bold)
                            .foregroundStyle(.white)
                            .scaleEffect(active ? 1 : 0.6)
                    }
                    .opacity(active ? 1 : 0)
                }
                .scaleEffect(active ? 1.14 : 1)
                .shadow(color: .black.opacity(active ? 0.45 : 0), radius: active ? 8 : 0, y: active ? 3 : 0)
                .zIndex(active ? 1 : 0)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: active)
        .help(click == .nothing ? "" : click == .nowPlaying ? "Open now playing" : click.title.replacingOccurrences(of: "Goes", with: "Go"))
        .disabled(track == nil || click == .nothing)
    }
}

/// Square artwork with a placeholder while loading.
public struct ArtworkView: View {
    let track: Track?
    let size: CGFloat
    let cornerRadius: CGFloat
    @State private var image: NSImage?
    @Environment(\.theme) private var theme

    public init(track: Track?, size: CGFloat, cornerRadius: CGFloat) {
        self.track = track
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let cornerRadius = theme.artworkRadius(cornerRadius, size: size)
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.quaternary)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity)
                } else {
                    Image(systemName: "music.note").themeFont(size * 0.4).foregroundStyle(.tertiary)
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            .task(id: track?.videoId) {
                guard let track else { image = nil; return }
                let loaded = await ArtworkLoader.shared.image(for: track, points: size)
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

/// Artwork, title, artists and "…" over the progress line (DESIGN.md → Progress).
///
/// At rest the line is a hairline from the artwork's left edge to the right edge of "…",
/// which ends the title row. Hovering the line thickens it, fades the title row and "…"
/// out and shows elapsed / remaining time in the title's place, as Apple Music does.
/// Click or drag to seek.
struct NowPlayingBlock: View {
    let engine: PlayerEngine
    var edits: LibraryEdits?
    var model: AppModel?
    let onExpand: () -> Void

    @State private var barHover = false
    @State private var timesHover = false
    @State private var dragFraction: Double?

    private var scrubbing: Bool { (barHover || timesHover || dragFraction != nil) && engine.duration != nil }

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        guard let d = engine.duration, d > 0 else { return 0 }
        return min(max(engine.currentTime / d, 0), 1)
    }

    var body: some View {
        // The title row alone takes part in layout, so it centres with the buttons;
        // the bar hangs below it as an overlay (as in Apple Music).
        ZStack(alignment: .bottom) {
            titleRow
                .opacity(scrubbing ? 0.12 : 1)
                .allowsHitTesting(!scrubbing)
            if scrubbing, let d = engine.duration {
                HStack {
                    Text(ProgressBar.format(fraction * d))
                    Spacer()
                    Text("\u{2013}" + ProgressBar.format(d - fraction * d))
                }
                .themeFont(13, .semibold).monospacedDigit()
                .foregroundStyle(.primary.opacity(0.92))
                .padding(.bottom, 1)
                .contentShape(Rectangle())
                .onHover { timesHover = $0 }
                .transition(.opacity)
            }
        }
        .frame(height: 32)
        .overlay(alignment: .bottom) {
            Group {
                if let peaks {
                    WaveformBar(peaks: peaks, fraction: fraction, live: liveFraction, onDrag: drag, onEnd: endDrag)
                        .transition(.opacity)
                } else {
                    ProgressBar(fraction: fraction, thick: scrubbing, onDrag: drag, onEnd: endDrag)
                }
            }
                .onHover { barHover = $0 }
                .disabled(engine.currentTrack == nil)
                .offset(y: 12) // bar centre 6pt below the artwork
        }
        .task(id: waveformKey) {
            guard model?.settings.progressStyle == .waveform, let id = engine.currentTrack?.videoId else { return }
            await WaveformStore.shared.load(id, streams: engine.streams)
        }
        .animation(.easeOut(duration: 0.18), value: scrubbing)
    }

    /// The song's waveform, when that's the chosen progress style and it's been made.
    private var peaks: [Float]? {
        guard model?.settings.progressStyle == .waveform, let id = engine.currentTrack?.videoId else { return nil }
        return WaveformStore.shared.peaks[id]
    }

    private var waveformKey: String {
        "\(model?.settings.progressStyle.rawValue ?? "")-\(engine.currentTrack?.videoId ?? "")"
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

    /// What clicking the artwork or title does (Settings → Layout → Player bar).
    private func perform(_ click: PlayerBarClick) {
        guard let track = engine.currentTrack else { return }
        switch click {
        case .nowPlaying: onExpand()
        case .album: if let id = track.album?.id { model?.open(.album(id)) }
        case .artist: if let id = track.artists.first?.id { model?.open(.artist(id)) }
        case .nothing: break
        }
    }

    private var artworkClick: PlayerBarClick { model?.settings.artworkClick ?? .nowPlaying }
    private var titleClick: PlayerBarClick { model?.settings.titleClick ?? .album }

    private var titleRow: some View {
        HStack(spacing: 7) {
            ExpandableArtwork(track: engine.currentTrack, click: artworkClick) { perform(artworkClick) }
            VStack(alignment: .leading, spacing: 1) {
                FadingText(engine.currentTrack?.title ?? "Not playing")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themeFont(13, .semibold)
                    .contentShape(Rectangle())
                    .onTapGesture { perform(titleClick) }
                    .help(engine.currentTrack == nil || titleClick == .nothing ? ""
                          : titleClick == .nowPlaying ? "Open now playing"
                          : titleClick.title.replacingOccurrences(of: "Goes", with: "Go"))
                FadingText(subtitle)
                    .themeFont(13)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .layoutPriority(-1) // the text gives way; "…" keeps its place
            Spacer(minLength: 8)
            if let edits, engine.currentTrack != nil {
                HeartButton(track: engine.currentTrack, edits: edits, size: 12)
                    .opacity(scrubbing ? 0 : 1)
                    .task(id: engine.currentTrack?.videoId) {
                        if let track = engine.currentTrack { await edits.lookUpLike(track) }
                    }
            }
            if let model {
                SleepTimerBadge(timer: model.sleepTimer, size: 11, showsText: false)
                    .opacity(scrubbing ? 0 : 1)
            }
            // Right edge flush with the bar's end, centred on the artwork (as Apple Music).
            moreMenu
                .opacity(scrubbing ? 0 : 1)
        }
    }

    private var subtitle: String {
        guard let t = engine.currentTrack else { return " " }
        if case .failed = engine.state { return "Couldn't play this song" }
        return t.artistLine
    }

    private var moreMenu: some View {
        Menu {
            if let track = engine.currentTrack { PlayingSongMenuItems(track: track, engine: engine, model: model) }
        } label: {
            Image(systemName: "ellipsis").themeFont(16, .medium)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .disabled(engine.currentTrack == nil)
    }
}

/// The bar itself: 3pt at rest, 7pt while scrubbing. The hit area stays 12pt tall.
struct ProgressBar: View {
    let fraction: Double
    let thick: Bool
    let onDrag: (Double) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.3))
                Capsule().fill(.primary.opacity(0.92))
                    .frame(width: max(g.size.width * fraction, thick ? 7 : 3))
            }
            .frame(height: thick ? 7 : 3)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    guard g.size.width > 0 else { return }
                    onDrag(min(max(v.location.x / g.size.width, 0), 1))
                }
                .onEnded { _ in onEnd() })
        }
        .frame(height: 12)
    }

    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded()))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Speaker icon that opens a volume slider.
struct VolumeButton: View {
    @Bindable var engine: PlayerEngine
    @State private var open = false

    private var volume: VolumeControl { VolumeControl(engine: engine) }

    private var symbol: String {
        switch volume.value {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    var body: some View {
        CapsuleButton(symbol: symbol, size: 16, help: "Volume") { open.toggle() }
            .frame(width: 24)
            .popover(isPresented: $open, arrowEdge: .top) {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { volume.value }, set: { volume.value = $0 }), in: 0...1).frame(width: 160)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
                .padding(14)
            }
    }
}

/// The system AirPlay route picker for the player's audio.
struct AirPlayButton: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.player = player
        v.isRoutePickerButtonBordered = false
        return v
    }

    func updateNSView(_ v: AVRoutePickerView, context: Context) {
        v.player = player
    }
}

/// Liquid Glass on macOS 26+, a thin material before that.
struct CapsuleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        }
    }
}
