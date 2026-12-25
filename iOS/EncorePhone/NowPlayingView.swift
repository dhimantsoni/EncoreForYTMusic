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
        GeometryReader { g in
            // Gaps are those of Apple Music on a 393 x 852 iPhone, scaled to this one.
            let unit = g.size.height / 759
            VStack(spacing: 0) {
                Button { model.isNowPlayingOpen = false } label: {
                    Capsule().fill(.white.opacity(0.4)).frame(width: 60, height: 5).frame(width: 120, height: 33, alignment: .top).padding(.top, 6)
                        .frame(height: panel == .artwork ? 33 : 19, alignment: .top).contentShape(.rect.inset(by: -8))
                }
                .accessibilityLabel("Close Now playing")
                if let track = engine.currentTrack {
                    if panel == .artwork {
                        Artwork(thumbnails: track.thumbnails, size: nil)
                            .aspectRatio(1, contentMode: .fit)
                            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                            .scaleEffect(engine.isPlaying || engine.state == .loading ? 1 : 0.84)
                            .animation(.spring(response: 0.5, dampingFraction: 0.75), value: engine.isPlaying)
                            .layoutPriority(1)
                        // What's left over goes here, so the controls stay put in every panel.
                        Spacer(minLength: 24 * unit)
                        title(track, artwork: false)
                    } else {
                        title(track, artwork: true).padding(.bottom, 4)
                        if panel == .lyrics { LyricsView(track: track) } else { QueueView() }
                    }
                    controls(unit).padding(.bottom, 22 * unit)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 32)
        .animation(.smooth(duration: 0.3), value: panel)
        .foregroundStyle(.white)
        .tint(.white)
        .background { Backdrop(track: engine.currentTrack) }
        .environment(\.colorScheme, .dark)
        .modifier(AddToPlaylist(isActive: model.isNowPlayingOpen))
        .onChange(of: engine.currentTrack == nil) { _, isEmpty in if isEmpty { model.isNowPlayingOpen = false } }
    }

    private func title(_ track: Track, artwork: Bool) -> some View {
        HStack(spacing: 12) {
            if artwork { Artwork(thumbnails: track.thumbnails, size: 72) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(track.title).font(artwork ? .headline : .title3.weight(.semibold)).lineLimit(1)
                    if track.isExplicit {
                        Image(systemName: "e.square.fill").font(.subheadline).foregroundStyle(.white.opacity(0.7)).accessibilityLabel("Explicit")
                    }
                }
                Text(track.artistLine).font(artwork ? .subheadline : .title3).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if model.canEdit {
                    let isLiked = model.edits.isLiked(track)
                    Button { model.edits.toggleLike(track) } label: {
                        icon(isLiked ? "heart.fill" : "heart").contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel(isLiked ? "Unlike" : "Like")
                }
                Menu { SongMenu(track: track) } label: { icon("ellipsis") }
                    .accessibilityLabel("More")
            }
            // The symbols, not their larger touch areas, line up with the edge.
            .padding(.trailing, -6)
        }
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.title3.weight(.medium)).frame(width: 44, height: 44).contentShape(.rect)
    }

    private func controls(_ unit: CGFloat) -> some View {
        let engine = model.engine
        return VStack(spacing: 0) {
            Scrubber(engine: engine).padding(.top, 16 * unit)
            row(spacing: 34) {
                transport("backward.fill", "Previous") { engine.previous() }
            } center: {
                Button { engine.togglePlayPause() } label: {
                    PlayPauseSymbol(engine: engine).font(.system(size: 48)).frame(width: 72, height: 64).contentShape(.rect)
                }
            } trailing: {
                transport("forward.fill", "Next") { engine.next() }.disabled(!engine.hasNext)
            }
            .padding(.top, 25 * unit)
            HStack(spacing: 14) {
                Image(systemName: "speaker.fill")
                VolumeSlider().frame(height: 30)
                Image(systemName: "speaker.wave.3.fill")
            }
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.6))
            .padding(.top, 40 * unit)
            row(spacing: 42) {
                toggle(.lyrics, "quote.bubble", "Lyrics")
            } center: {
                RoutePicker().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
            } trailing: {
                toggle(.queue, "list.bullet", "Playing next")
                    .overlay(alignment: .topTrailing) {
                        if engine.autoplay {
                            Image(systemName: "infinity").font(.caption2.bold()).frame(width: 20, height: 20)
                                .background(.white.opacity(0.15), in: .circle).offset(x: 8, y: -6).accessibilityHidden(true)
                        }
                    }
            }
            .padding(.top, 14 * unit)
        }
    }

    /// Three buttons at the same places in every row, so the rows line up.
    private func row(spacing: CGFloat, @ViewBuilder _ leading: () -> some View, @ViewBuilder center: () -> some View, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: spacing) {
            leading().frame(width: 72)
            center().frame(width: 72)
            trailing().frame(width: 72)
        }
        .frame(maxWidth: .infinity)
    }

    private func transport(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 30)).frame(width: 72, height: 64).contentShape(.rect) }
            .accessibilityLabel(label)
    }

    private func toggle(_ which: Panel, _ symbol: String, _ label: String) -> some View {
        let isOn = panel == which
        return Button { panel = isOn ? .artwork : which } label: {
            Image(systemName: symbol).font(isOn ? .body.weight(.semibold) : .title3.weight(.medium))
                .symbolVariant(isOn ? .fill : .none)
                .foregroundStyle(isOn ? .black.opacity(0.7) : .white.opacity(0.7))
                .frame(width: 38, height: 38)
                .background(.white.opacity(isOn ? 0.55 : 0), in: .circle)
                .frame(width: 44, height: 44).contentShape(.rect)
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
        VStack(spacing: 0) {
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.25))
                    .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(dragged == nil ? 0.65 : 1)).frame(width: g.size.width * time / length) }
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

/// The phone's own volume.
#if targetEnvironment(simulator)
/// The simulator has no volume to show, so this only holds its place.
private struct VolumeSlider: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.25)).overlay(alignment: .leading) {
            Capsule().fill(.white.opacity(0.8)).containerRelativeFrame(.horizontal) { w, _ in w * 0.4 }
        }
        .frame(height: 7).accessibilityHidden(true)
    }
}
#else
private struct VolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.tintColor = .white
        return view
    }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
#endif

private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white.withAlphaComponent(0.7)
        view.activeTintColor = .white
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Fades the top and bottom of a list instead of cutting it off.
struct EdgeFade: View {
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
        .padding(.top, 12)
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
