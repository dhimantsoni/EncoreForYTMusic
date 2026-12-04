//
//  NowPlayingView.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import CoreImage
import PlayerKit
import SwiftUI
import YTMusicKit

/// The full now-playing view that covers the whole window (DESIGN.md → Now playing).
///
/// Artwork, title and controls on the left; lyrics or queue as a panel on the right.
/// With no panel open, the left side sits in the middle. Glass capsules hold the window
/// controls in three corners, over a slowly drifting blur of the artwork.
public struct NowPlayingView: View {
    @Bindable var engine: PlayerEngine
    let lyrics: LyricsStore?
    let edits: LibraryEdits?
    @Binding var isLyricsOpen: Bool
    @Binding var isQueueOpen: Bool
    var onClose: () -> Void

    public init(engine: PlayerEngine, lyrics: LyricsStore?, edits: LibraryEdits? = nil, isLyricsOpen: Binding<Bool>,
                isQueueOpen: Binding<Bool>, onClose: @escaping () -> Void) {
        self.engine = engine
        self.lyrics = lyrics
        self.edits = edits
        _isLyricsOpen = isLyricsOpen
        _isQueueOpen = isQueueOpen
        self.onClose = onClose
    }

    private var panelOpen: Bool { isLyricsOpen || isQueueOpen }
    private let capsuleHeight: CGFloat = 28
    /// Below the title-bar strip (28pt), so the strip stays free for dragging the window.
    private let capsuleTop: CGFloat = 36

    public var body: some View {
        GeometryReader { g in
            let columnWidth = panelOpen ? g.size.width / 2 : g.size.width
            // Big enough to lead the view, small enough that the controls always fit below.
            // About 45% of the window's height, as Apple Music.
            let art = min(max(min(columnWidth * 0.5, g.size.height * 0.46), 180), 520)

            HStack(spacing: 0) {
                NowPlayingColumn(engine: engine, artworkSize: art, edits: edits)
                    .frame(width: columnWidth)
                if panelOpen {
                    panel
                        .frame(width: g.size.width / 2)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .overlay(alignment: .topLeading) { windowControls }
        .overlay(alignment: .topTrailing) { outputControls }
        .overlay(alignment: .bottomTrailing) { panelToggles }
        .background { ArtworkBackdrop(track: engine.currentTrack) }
        .environment(\.colorScheme, .dark)
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: panelOpen)
    }

    // MARK: Corners

    /// Top left, under the traffic lights. Esc closes too.
    private var windowControls: some View {
        HStack(spacing: 2) {
            GlassIconButton(symbol: "xmark", help: "Close", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 1)
        .frame(height: capsuleHeight)
        .modifier(CapsuleGlass())
        .padding(.leading, 14)
        .padding(.top, capsuleTop)
    }

    private var outputControls: some View {
        HStack(spacing: 10) {
            AirPlayButton(player: engine.avPlayer)
                .frame(width: 18, height: 18)
                .help("AirPlay")
            Divider().frame(height: 14)
            VolumeSlider(value: Double(engine.volume)) { engine.volume = Float($0) }
                .frame(width: 104)
            SpeakerIcon(volume: engine.volume)
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: capsuleHeight)
        .modifier(CapsuleGlass())
        .padding(.trailing, 14)
        .padding(.top, capsuleTop)
    }

    private var panelToggles: some View {
        HStack(spacing: 2) {
            GlassIconButton(symbol: "quote.bubble", help: isLyricsOpen ? "Hide lyrics" : "Lyrics",
                            isOn: isLyricsOpen) {
                isLyricsOpen.toggle()
                if isLyricsOpen { isQueueOpen = false }
            }
            GlassIconButton(symbol: "list.bullet", help: isQueueOpen ? "Hide queue" : "Playing next",
                            isOn: isQueueOpen, fillSuffix: false) {
                isQueueOpen.toggle()
                if isQueueOpen { isLyricsOpen = false }
            }
        }
        .padding(3)
        .modifier(CapsuleGlass())
        .padding(14)
    }

    // MARK: Panel

    /// Lyrics or the queue.
    @ViewBuilder private var panel: some View {
        Group {
            if isLyricsOpen, let lyrics {
                LyricsPanel(engine: engine, store: lyrics)
            } else {
                QueuePanel(engine: engine)
                    .frame(maxWidth: 520, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.top, 76)
        .padding(.bottom, 56)
        .padding(.trailing, 64)
    }
}

// MARK: - Left column

/// Artwork, title, progress and transport, all as wide as the artwork at full size.
/// When paused the artwork shrinks a little (the controls keep their width).
struct NowPlayingColumn: View {
    @Bindable var engine: PlayerEngine
    let artworkSize: CGFloat
    var edits: LibraryEdits?

    @State private var barHover = false
    @State private var dragFraction: Double?

    private var playing: Bool { engine.isPlaying || engine.state == .loading }

    private var fraction: Double {
        if let dragFraction { return dragFraction }
        guard let d = engine.duration, d > 0 else { return 0 }
        return min(max(engine.currentTime / d, 0), 1)
    }

    var body: some View {
        VStack(spacing: 0) {
            ArtworkView(track: engine.currentTrack, size: artworkSize, cornerRadius: 10)
                .shadow(color: .black.opacity(playing ? 0.38 : 0.22), radius: playing ? 28 : 14, y: playing ? 14 : 6)
                .scaleEffect(playing ? 1 : 0.78)
                .animation(.spring(response: 0.5, dampingFraction: 0.72), value: playing)
                .frame(width: artworkSize, height: artworkSize)
                .padding(.bottom, 22)

            titleRow
                .padding(.bottom, 14)

            ProgressBar(fraction: fraction, thick: barHover || dragFraction != nil,
                        onDrag: { f in if engine.duration != nil { dragFraction = f } },
                        onEnd: {
                            if let f = dragFraction, let d = engine.duration { engine.seek(to: f * d) }
                            dragFraction = nil
                        })
                .onHover { barHover = $0 }
                .animation(.easeOut(duration: 0.18), value: barHover)
                .disabled(engine.currentTrack == nil)

            timesRow
                .padding(.bottom, 12)

            transport
        }
        .frame(width: artworkSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                FadingText(engine.currentTrack?.title ?? "Not playing")
                    .font(.system(size: 13, weight: .semibold))
                FadingText(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(-1)

            if let edits {
                HeartButton(track: engine.currentTrack, edits: edits, size: 11, circled: true)
            }
            moreMenu
        }
    }

    /// "Artist — Album", as Apple Music.
    private var subtitle: String {
        guard let t = engine.currentTrack else { return " " }
        if case .failed = engine.state { return "Couldn't play this song" }
        return [t.artistLine, t.album?.name].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " — ")
    }

    private var moreMenu: some View {
        Menu {
            Button("Start radio") {
                guard let t = engine.currentTrack else { return }
                Task { try? await engine.playRadio(for: t) }
            }
            Button("Copy song link") {
                guard let t = engine.currentTrack else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("https://music.youtube.com/watch?v=\(t.videoId)", forType: .string)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.white.opacity(0.14), in: Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
        .disabled(engine.currentTrack == nil)
    }

    private var timesRow: some View {
        let d = engine.duration ?? 0
        let elapsed = fraction * d
        return ZStack {
            HStack {
                Text(ProgressBar.format(elapsed))
                Spacer()
                Text("\u{2013}" + ProgressBar.format(max(d - elapsed, 0)))
            }
            if let quality {
                Text(quality)
            }
        }
        .font(.system(size: 10, weight: .medium).monospacedDigit())
        .foregroundStyle(.secondary)
        .opacity(engine.duration == nil ? 0 : 1)
        .padding(.top, 2)
    }

    /// The stream actually playing, e.g. "AAC 256" (Premium) or "AAC 128".
    private var quality: String? {
        guard let s = engine.currentStream else { return nil }
        switch s.formatId {
        case "141": return "AAC 256"
        case "140": return "AAC 128"
        case "251": return "Opus 160"
        default:
            guard let kbps = s.bitrateKbps else { return nil }
            let codec = (s.codec ?? "").hasPrefix("opus") ? "Opus" : "AAC"
            return "\(codec) \(Int(kbps.rounded()))"
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            CapsuleButton(symbol: "shuffle", size: 15, tint: engine.isShuffled ? .primary : .secondary,
                          help: engine.isShuffled ? "Turn off shuffle" : "Shuffle") { engine.toggleShuffle() }
                .overlay(alignment: .bottom) { activeDot(engine.isShuffled) }
            Spacer()
            CapsuleButton(symbol: "backward.fill", size: 24, help: "Previous") { engine.previous() }
            Spacer()
            CapsuleButton(symbol: playing ? "pause.fill" : "play.fill", size: 30,
                          help: engine.isPlaying ? "Pause" : "Play") { engine.togglePlayPause() }
                .frame(width: 34)
            Spacer()
            CapsuleButton(symbol: "forward.fill", size: 24, help: "Next") { engine.next() }
                .disabled(!engine.hasNext)
            Spacer()
            CapsuleButton(symbol: engine.repeatMode == .one ? "repeat.1" : "repeat", size: 15,
                          tint: engine.repeatMode == .off ? .secondary : .primary, help: repeatHelp) {
                engine.repeatMode = switch engine.repeatMode { case .off: .all; case .all: .one; case .one: .off }
            }
            .overlay(alignment: .bottom) { activeDot(engine.repeatMode != .off) }
        }
        .disabled(engine.currentTrack == nil)
    }

    /// Shuffle and repeat are white here (the background is already coloured), with a dot when on.
    private func activeDot(_ on: Bool) -> some View {
        Circle().fill(.primary).frame(width: 3, height: 3).offset(y: 8).opacity(on ? 1 : 0)
    }

    private var repeatHelp: String {
        switch engine.repeatMode {
        case .off: "Repeat"
        case .all: "Repeat one"
        case .one: "Turn off repeat"
        }
    }
}

// MARK: - Pieces

/// A symbol in a glass capsule; `isOn` fills it with a solid white circle.
struct GlassIconButton: View {
    let symbol: String
    let help: String
    var isOn = false
    /// Switch to the symbol's ".fill" variant when on (not every symbol has one).
    var fillSuffix = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn && fillSuffix ? symbol + ".fill" : symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? Color.black.opacity(0.85) : .primary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(.white).opacity(isOn ? 1 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(CapsuleButtonStyle())
        .help(help)
        .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

/// Star and "…" beside the title: small round glass buttons.
struct RoundGlassButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(.white.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(CapsuleButtonStyle())
        .help(help)
    }
}

/// Volume as Apple Music draws it: a thin track, the level filled in white, and a white
/// pill knob riding on it. A real `NSSlider` underneath, so clicking and dragging are
/// AppKit's own tracking (and never mistaken for dragging the window).
struct VolumeSlider: NSViewRepresentable {
    let value: Double
    let onChange: (Double) -> Void

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: value, minValue: 0, maxValue: 1,
                              target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        slider.cell = PillSliderCell()
        slider.minValue = 0
        slider.maxValue = 1
        slider.doubleValue = value
        slider.isContinuous = true
        slider.target = context.coordinator
        slider.action = #selector(Coordinator.changed(_:))
        slider.toolTip = "Volume"
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.onChange = onChange
        if abs(slider.doubleValue - value) > 0.001 { slider.doubleValue = value }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onChange: onChange) }

    final class Coordinator: NSObject {
        var onChange: (Double) -> Void
        init(onChange: @escaping (Double) -> Void) { self.onChange = onChange }
        @objc func changed(_ sender: NSSlider) { onChange(sender.doubleValue) }
    }
}

/// Draws the volume slider: 4pt track (25% white), filled part 85% white, 22x13 pill knob.
final class PillSliderCell: NSSliderCell {
    private let knobSize = NSSize(width: 22, height: 13)

    override var knobThickness: CGFloat { knobSize.width }

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let bounds = controlView?.bounds ?? rect
        let track = NSRect(x: bounds.minX + 1, y: bounds.midY - 2, width: bounds.width - 2, height: 4)
        NSColor.white.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        var filled = track
        filled.size.width = max(knobRect(flipped: flipped).midX - track.minX, 0)
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: filled, xRadius: 2, yRadius: 2).fill()
    }

    override func drawKnob(_ knobRect: NSRect) {
        let pill = NSRect(x: knobRect.midX - knobSize.width / 2, y: knobRect.midY - knobSize.height / 2,
                          width: knobSize.width, height: knobSize.height)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 2
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: pill, xRadius: knobSize.height / 2, yRadius: knobSize.height / 2).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// The speaker beside the volume slider: one, two or three waves for the level, the
/// slash when silent.
struct SpeakerIcon: View {
    let volume: Float

    private var symbol: String {
        switch volume {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    var body: some View {
        icon
            .font(.system(size: 14, weight: .medium))
            .frame(width: 24, alignment: .leading)
    }

    /// Switches straight to the new symbol, with no animation.
    private var icon: some View {
        Image(systemName: symbol)
            .transaction { $0.animation = nil }
    }
}

/// The artwork, blurred far past recognition and drifting slowly, dimmed so white text reads.
/// Crossfades when the song changes.
struct ArtworkBackdrop: View {
    let track: Track?
    @State private var image: NSImage?

    var body: some View {
        GeometryReader { g in
            let side = max(g.size.width, g.size.height)
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    Color(white: 0.18)
                    if let image {
                        ZStack {
                            Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                                .frame(width: side * 1.9, height: side * 1.9)
                                .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 150) / 150 * 360))
                                .offset(x: cos(t / 23) * side * 0.08, y: sin(t / 31) * side * 0.08)
                            Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                                .frame(width: side * 0.85, height: side * 0.85)
                                // Soft edges, so the drifting layer never shows a corner.
                                .mask(RadialGradient(colors: [.white, .clear], center: .center,
                                                     startRadius: side * 0.12, endRadius: side * 0.42))
                                .rotationEffect(.degrees(-t.truncatingRemainder(dividingBy: 110) / 110 * 360))
                                .offset(x: sin(t / 19) * side * 0.18, y: cos(t / 27) * side * 0.14)
                                .opacity(0.75)
                        }
                        .id(track?.videoId)
                        .transition(.opacity)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
                .drawingGroup()
                .blur(radius: 40, opaque: true)
                .overlay(Color.black.opacity(0.3))
            }
        }
        .clipped()
        .ignoresSafeArea()
        .task(id: track?.videoId) {
            guard let track else { image = nil; return }
            guard let cg = await ArtworkLoader.shared.image(for: track, points: 120)?
                .cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let blurred = await Task.detached(priority: .utility) { Self.blurred(cg) }.value
            guard !Task.isCancelled, let blurred else { return }
            withAnimation(.easeInOut(duration: 1.2)) {
                image = NSImage(cgImage: blurred, size: NSSize(width: blurred.width, height: blurred.height))
            }
        }
    }

    /// Shrinks the artwork to 64px and blurs it there once per song, so every frame only
    /// moves an already-soft image (cheap, and smooth however far it is scaled up).
    nonisolated static func blurred(_ cg: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cg)
        let scale = 64 / max(input.extent.width, input.extent.height)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let soft = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 5)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25])
            .cropped(to: small.extent)
        return CIContext().createCGImage(soft, from: small.extent)
    }
}
