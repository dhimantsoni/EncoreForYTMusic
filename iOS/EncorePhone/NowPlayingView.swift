//
//  NowPlayingView.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import AVKit
import CoreImage.CIFilterBuiltins
import MediaPlayer
import PlayerKit
import SwiftUI
import YTMusicKit

/// The full-screen player. Lyrics and Playing next replace the artwork; the controls stay put.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @State private var panel = Panel.artwork

    enum Panel { case artwork, lyrics, queue }

    var body: some View {
        let engine = model.engine
        VStack(spacing: 0) {
            Button { model.isNowPlayingOpen = false } label: {
                Capsule().fill(.white.opacity(0.5)).frame(width: 38, height: 5).frame(width: 88, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Close Now playing")
            if let track = engine.currentTrack {
                if panel == .artwork {
                    Spacer(minLength: 0)
                    Artwork(thumbnails: track.thumbnails, size: nil)
                        .frame(maxWidth: 340, maxHeight: 340)
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                        .scaleEffect(engine.isPlaying || engine.state == .loading ? 1 : 0.84)
                        .animation(.spring(response: 0.5, dampingFraction: 0.75), value: engine.isPlaying)
                    Spacer(minLength: 0)
                    title(track, artwork: false).padding(.bottom, 12)
                } else {
                    title(track, artwork: true).padding(.bottom, 8)
                    if panel == .lyrics { LyricsView(track: track) } else { QueueView() }
                }
                controls
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 8)
        .animation(.smooth(duration: 0.3), value: panel)
        .foregroundStyle(.white)
        .tint(.white)
        .background { Backdrop(track: engine.currentTrack) }
        .environment(\.colorScheme, .dark)
        .onChange(of: engine.currentTrack == nil) { _, isEmpty in if isEmpty { model.isNowPlayingOpen = false } }
    }

    private func title(_ track: Track, artwork: Bool) -> some View {
        HStack(spacing: 12) {
            if artwork { Artwork(thumbnails: track.thumbnails, size: 60) }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title).font(artwork ? .headline : .title2.bold()).lineLimit(1)
                Text(track.artistLine).font(artwork ? .subheadline : .title3).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.isSignedIn == true {
                let isLiked = model.isLiked(track)
                Button { model.toggleLike(track) } label: {
                    Image(systemName: isLiked ? "heart.fill" : "heart").font(.title3).frame(width: 44, height: 44)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(isLiked ? "Unlike" : "Like")
            }
            Menu { SongMenu(track: track) } label: { Image(systemName: "ellipsis").font(.title3).frame(width: 44, height: 44) }
                .accessibilityLabel("More")
        }
    }

    private var controls: some View {
        let engine = model.engine
        return VStack(spacing: 14) {
            Scrubber(engine: engine)
            HStack {
                transport("backward.fill", "Previous", .title) { engine.previous() }
                Button { engine.togglePlayPause() } label: {
                    PlayPauseSymbol(engine: engine).font(.system(size: 44)).frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect)
                }
                transport("forward.fill", "Next", .title) { engine.next() }.disabled(!engine.hasNext)
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill")
                VolumeSlider().frame(height: 30)
                Image(systemName: "speaker.wave.3.fill")
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.7))
            HStack {
                toggle(.lyrics, "quote.bubble", "Lyrics")
                Spacer()
                RoutePicker().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
                Spacer()
                toggle(.queue, "list.bullet", "Playing next")
            }
            .padding(.horizontal, 24)
        }
        .padding(.top, 8)
    }

    private func transport(_ symbol: String, _ label: String, _ font: Font, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(font).frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect) }
            .accessibilityLabel(label)
    }

    private func toggle(_ which: Panel, _ symbol: String, _ label: String) -> some View {
        let isOn = panel == which
        return Button { panel = isOn ? .artwork : which } label: {
            Image(systemName: symbol).font(.title3).frame(width: 44, height: 44)
                .background(.white.opacity(isOn ? 0.25 : 0), in: .rect(cornerRadius: 12))
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The progress bar: drag it to move through the song.
private struct Scrubber: View {
    let engine: PlayerEngine
    @State private var dragged: Double?

    var body: some View {
        let length = max(engine.duration ?? 0, 1)
        let time = dragged ?? min(engine.currentTime, length)
        VStack(spacing: 2) {
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.25))
                    .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(dragged == nil ? 0.8 : 1)).frame(width: g.size.width * time / length) }
                    .clipShape(.capsule)
                    .frame(height: dragged == nil ? 7 : 12)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { dragged = min(max($0.location.x / g.size.width, 0), 1) * length }
                        .onEnded { _ in if let dragged { engine.seek(to: dragged) }; dragged = nil })
            }
            .frame(height: 30)
            .animation(.smooth(duration: 0.2), value: dragged == nil)
            HStack {
                Text(Self.format(time))
                Spacer()
                Text("-" + Self.format(length - time))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(Self.format(time)) of \(Self.format(length))")
        .accessibilityAdjustableAction { engine.seek(to: min(max(engine.currentTime + ($0 == .increment ? 15 : -15), 0), length)) }
    }

    private static func format(_ s: Double) -> String {
        Duration.seconds(s.rounded(.down)).formatted(.time(pattern: s >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// The phone's own volume (not shown by the simulator).
private struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.tintColor = .white
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Lyrics that follow the song. Tap a line to jump to it.
private struct LyricsView: View {
    @Environment(AppModel.self) private var model
    let track: Track

    var body: some View {
        Group {
            switch model.lyrics.status(of: track) {
            case .loading: ProgressView().frame(maxHeight: .infinity)
            case .none: ContentUnavailableView("No lyrics for this song", systemImage: "quote.bubble")
            case .failed: ContentUnavailableView("Couldn't load the lyrics", systemImage: "wifi.exclamationmark")
            case .found(let lyrics): if lyrics.isTimed { timed(lyrics) } else { plain(lyrics) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: track.videoId) { await model.lyrics.load(track) }
    }

    private func timed(_ lyrics: Lyrics) -> some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
            let now = model.engine.avPlayer.currentTime().seconds
            TimedLines(lyrics: lyrics, current: lyrics.lineIndex(at: now.isFinite ? now : 0), font: model.settings.lyricsFont) {
                model.engine.seek(to: $0)
            }
            .equatable()
        }
    }

    private func plain(_ lyrics: Lyrics) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                Text(lyrics.text).font(model.settings.lyricsFont.bold())
                if let source = lyrics.source { Text(source).font(.caption).foregroundStyle(.white.opacity(0.6)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 20)
        }
        .mask(EdgeFade())
    }
}

private struct TimedLines: View, Equatable {
    let lyrics: Lyrics
    let current: Int?
    let font: Font
    let seek: (TimeInterval) -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool { a.current == b.current && a.lyrics == b.lyrics && a.font == b.font }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { i, line in
                        Button { seek(line.start) } label: {
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .font(font.bold())
                                .multilineTextAlignment(.leading)
                                .opacity(i == current ? 1 : 0.4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(.rect)
                        }
                        .id(i)
                    }
                    if let source = lyrics.source { Text(source).font(.caption).foregroundStyle(.white.opacity(0.6)) }
                }
                .padding(.vertical, 60)
                .animation(.easeOut(duration: 0.3), value: current)
            }
            .mask(EdgeFade())
            .onChange(of: current, initial: true) { _, line in
                withAnimation(.smooth(duration: 0.6)) { proxy.scrollTo(line ?? 0, anchor: UnitPoint(x: 0, y: 0.3)) }
            }
        }
    }
}

private struct EdgeFade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.08),
                               .init(color: .white, location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
    }
}

/// Playing next: shuffle, repeat and autoplay, then the songs. Touch and hold to reorder,
/// swipe to remove.
private struct QueueView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let engine = model.engine
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                mode("shuffle", "Shuffle", isOn: engine.isShuffled) { engine.toggleShuffle() }
                mode(engine.repeatMode == .one ? "repeat.1" : "repeat", engine.repeatMode == .one ? "Repeat one" : "Repeat", isOn: engine.repeatMode != .off) {
                    engine.repeatMode = switch engine.repeatMode { case .off: .all; case .all: .one; case .one: .off }
                }
                mode("infinity", "Autoplay", isOn: engine.autoplay) { UserDefaults.standard.set(!engine.autoplay, forKey: "autoplay") }
            }
            List {
                Section {
                    if engine.upNext.isEmpty {
                        Text("Nothing in the queue").foregroundStyle(.white.opacity(0.6)).listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                    ForEach(engine.upNext) { row($0) }
                        .onMove { from, to in
                            // The engine counts from the start of the whole queue.
                            let first = (engine.currentIndex ?? -1) + 1
                            engine.move(fromOffsets: IndexSet(from.map { $0 + first }), toOffset: to + first)
                        }
                        .onDelete { offsets in offsets.map { engine.upNext[$0].id }.forEach(engine.remove) }
                } header: {
                    Text(engine.source.map { "Playing next from \($0)" } ?? "Playing next").lineLimit(1).listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
                if !engine.autoplayUpNext.isEmpty {
                    Section {
                        ForEach(engine.autoplayUpNext) { row($0) }
                            .onDelete { offsets in offsets.map { engine.autoplayUpNext[$0].id }.forEach(engine.remove) }
                    } header: {
                        Text("Autoplay").listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .mask(EdgeFade())
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ entry: QueueEntry) -> some View {
        Button { model.engine.skip(to: entry.id) } label: {
            HStack(spacing: 12) {
                Artwork(thumbnails: entry.track.thumbnails, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.track.title).lineLimit(1)
                    Text(entry.track.artistLine).font(.subheadline).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                if !entry.isAutoplay { Image(systemName: "line.3.horizontal").foregroundStyle(.white.opacity(0.4)).accessibilityHidden(true) }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 4))
    }

    private func mode(_ symbol: String, _ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isOn ? .black : .white)
                .background(.white.opacity(isOn ? 0.85 : 0.15), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The song's artwork, blurred and slowly turning. Still when Reduce Motion is on.
private struct Backdrop: View {
    let track: Track?
    @State private var image: Image?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let side = max(g.size.width, g.size.height)
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion || image == nil)) { timeline in
                let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    Color(white: 0.18)
                    if let image {
                        image.resizable().frame(width: side * 1.7, height: side * 1.7)
                            .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 120) * 3))
                            .id(track?.videoId)
                            .transition(.opacity)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
                .overlay(.black.opacity(0.35))
            }
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: track?.videoId) {
            guard let url = track?.thumbnails.best(atLeast: 120)?.resized(to: 120),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let blurred = await Self.blurred(data), !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1)) { image = Image(decorative: blurred, scale: 1) }
        }
    }

    /// Blurred once per song at a small size, so each frame only turns a soft picture.
    @concurrent private static func blurred(_ data: Data) async -> CGImage? {
        guard let input = CIImage(data: data) else { return nil }
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma: 16)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.4])
        return CIContext().createCGImage(soft, from: input.extent)
    }
}
