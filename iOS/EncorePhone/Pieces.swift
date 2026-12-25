//
//  Pieces.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// Square artwork at `size` points, or filling its width when `size` is nil.
struct Artwork: View {
    let thumbnails: [Thumbnail]
    var size: CGFloat?
    var isRound = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isRound ? 1000 : (size ?? 160) > 100 ? 10 : 6, style: .continuous)
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(width: size, height: size)
            .overlay {
                let pixels = Int((size ?? 200) * 3)
                AsyncImage(url: (thumbnails.best(atLeast: pixels))?.resized(to: pixels)) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Rectangle().fill(.quaternary).overlay { Image(systemName: isRound ? "music.microphone" : "music.note").foregroundStyle(.secondary) }
                }
            }
            .clipShape(shape)
            .accessibilityHidden(true)
    }
}

/// What a page shows while it loads, and when it couldn't.
struct Loadable<Value, Content: View>: View {
    /// Loads again when this changes.
    var id: AnyHashable = 0
    let load: () async throws -> Value
    @ViewBuilder let content: (Value) -> Content
    @State private var value: Value?
    @State private var error: Error?
    @State private var attempt = 0
    /// Counts loads, so the page starts over with what each one brought.
    @State private var generation = 0
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let value {
                content(value).id(generation)
            } else if error != nil {
                ContentUnavailableView {
                    Label("Couldn't load this page", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection and try again.")
                } actions: {
                    Button("Try again") { attempt += 1 }.buttonStyle(.bordered)
                    if model.downloads.hasDownloads { Button("Go to downloads") { model.open(.downloads) } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: [id, AnyHashable(attempt)]) {
            guard value == nil || loadedID != id else { return }
            error = nil
            await fetch()
        }
        .refreshable { await fetch() }
    }

    @State private var loadedID: AnyHashable?

    private func fetch() async {
        do {
            value = try await load()
            generation += 1
            loadedID = id
        } catch {
            // Leaving the page cancels the load: not a failure to show.
            if !Task.isCancelled, value == nil { self.error = error }
        }
    }
}

/// The things you can do with a song, for "…" buttons and long presses.
struct SongMenu: View {
    @Environment(AppModel.self) private var model
    let track: Track
    /// Takes the song out of the playlist it's shown in, when that's yours.
    var onRemove: (() -> Void)?

    var body: some View {
        if model.canEdit {
            let isLiked = model.edits.isLiked(track)
            Button(isLiked ? "Unlike" : "Like", systemImage: isLiked ? "heart.slash" : "heart") { model.edits.toggleLike(track) }
            Button("Add to playlist…", systemImage: "text.badge.plus") { model.addToPlaylist([track]) }
        }
        switch model.downloads.state(track.videoId) {
        case .done: Button("Remove download", systemImage: "arrow.down.circle.fill") { model.downloads.remove([track]) }
        case .queued, .downloading: Button("Downloading…", systemImage: "arrow.down.circle.dotted") {}.disabled(true)
        case .none, .failed: Button("Download", systemImage: "arrow.down.circle") { model.download([track]) }
        }
        Divider()
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.playNext(track) }
        Button("Add to queue", systemImage: "text.append") { model.addToQueue(track) }
        Button("Start radio", systemImage: "dot.radiowaves.left.and.right") { model.playRadio(track) }
        Divider()
        if let id = track.album?.id { Button("Go to album", systemImage: "square.stack") { model.open(.album(id)) } }
        if let id = track.artists.first(where: { $0.id != nil })?.id {
            Button("Go to artist", systemImage: "music.microphone") { model.open(.artist(id)) }
        }
        ShareLink(item: URL(string: "https://music.youtube.com/watch?v=\(track.videoId)")!)
        if let onRemove {
            Divider()
            Button("Remove from this playlist", systemImage: "minus.circle", role: .destructive, action: onRemove)
        }
    }
}

/// A song in a list: artwork (or its number on an album), title, artist and "…".
struct SongRow: View {
    @Environment(AppModel.self) private var model
    let track: Track
    var number: Int?
    var onRemove: (() -> Void)?
    let action: () -> Void

    private var isCurrent: Bool { model.engine.currentTrack?.videoId == track.videoId }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: action) {
                HStack(spacing: 12) {
                    if let number {
                        Group {
                            if isCurrent { playing } else { Text("\(number)").foregroundStyle(.secondary).monospacedDigit() }
                        }
                        .frame(minWidth: 24)
                    } else {
                        Artwork(thumbnails: track.thumbnails, size: 48)
                            .overlay { if isCurrent { playing.padding(6).background(.regularMaterial, in: .circle) } }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(track.title).lineLimit(1).foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                            if track.isExplicit {
                                Image(systemName: "e.square.fill").font(.caption).foregroundStyle(.secondary).accessibilityLabel("Explicit")
                            }
                            DownloadMark(state: model.downloads.state(track.videoId))
                        }
                        if number == nil {
                            Text(track.artistLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            Menu { SongMenu(track: track, onRemove: onRemove) } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
            }
            .tint(.primary)
            .accessibilityLabel("More for \(track.title)")
        }
        .contextMenu { SongMenu(track: track, onRemove: onRemove) }
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 8))
    }

    private var playing: some View {
        Image(systemName: "waveform")
            .symbolEffect(.variableColor.iterative, isActive: model.engine.isPlaying)
            .foregroundStyle(.tint)
            .accessibilityLabel("Playing")
    }
}

/// An album, playlist, artist or song as a card in a shelf or grid.
struct Card: View {
    @Environment(AppModel.self) private var model
    let item: SearchResult

    var body: some View {
        switch item {
        case .song(let t), .video(let t), .episode(let t):
            Button { model.playRadio(t) } label: { label(t.thumbnails, t.title, t.artistLine) }
                .buttonStyle(.plain)
                .contextMenu { SongMenu(track: t) }
        case .album(let a):
            link(.album(a.browseId), a.thumbnails, a.title, a.artists.isEmpty ? a.year ?? "Album" : a.artists.map(\.name).joined(separator: ", "))
        case .playlist(let p):
            link(.playlist(p.playlistId), p.thumbnails, p.title, p.subtitle ?? p.authors.map(\.name).joined(separator: ", "))
        case .artist(let a):
            link(.artist(a.browseId), a.thumbnails, a.name, "Artist", isRound: true)
        case .other: EmptyView()
        }
    }

    private func link(_ route: Route, _ art: [Thumbnail], _ title: String, _ subtitle: String, isRound: Bool = false) -> some View {
        NavigationLink(value: route) { label(art, title, subtitle, isRound: isRound) }.buttonStyle(.plain)
    }

    private func label(_ art: [Thumbnail], _ title: String, _ subtitle: String, isRound: Bool = false) -> some View {
        VStack(alignment: isRound ? .center : .leading, spacing: 2) {
            Artwork(thumbnails: art, isRound: isRound).padding(.bottom, 4)
            Text(title).font(.subheadline).lineLimit(1)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The same things as rows, for search results and long lists.
struct ItemRow: View {
    @Environment(AppModel.self) private var model
    let item: SearchResult

    var body: some View {
        switch item {
        case .song(let t), .video(let t), .episode(let t): SongRow(track: t) { model.playRadio(t) }
        case .album(let a):
            row(.album(a.browseId), a.thumbnails, a.title, (["Album"] + a.artists.map(\.name)).joined(separator: " · "))
        case .playlist(let p): row(.playlist(p.playlistId), p.thumbnails, p.title, p.subtitle ?? "Playlist")
        case .artist(let a): row(.artist(a.browseId), a.thumbnails, a.name, "Artist", isRound: true)
        case .other: EmptyView()
        }
    }

    private func row(_ route: Route, _ art: [Thumbnail], _ title: String, _ subtitle: String, isRound: Bool = false) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 12) {
                Artwork(thumbnails: art, size: 48, isRound: isRound)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(1)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }
}

extension SearchResult {
    var isShown: Bool { if case .other = self { false } else { true } }
}

/// Wide Play and Shuffle buttons.
struct PlayButtons: View {
    let play: () -> Void
    let shuffle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            button("Play", "play.fill", play)
            button("Shuffle", "shuffle", shuffle)
        }
    }

    private func button(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).fontWeight(.semibold).frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
            .controlSize(.large)
    }
}
