//
//  CollectionPages.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// The top of an album or playlist: centred artwork, title, who made it, Play and Shuffle.
private struct CollectionHeader: View {
    @Environment(AppModel.self) private var model
    let thumbnails: [Thumbnail]
    let title: String
    let artists: [ArtistRef]
    let details: String
    let play: () -> Void
    let shuffle: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Artwork(thumbnails: thumbnails, size: 240)
                .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
                .padding(.bottom, 14)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if !artists.isEmpty {
                let name = artists.map(\.name).joined(separator: ", ")
                if let id = artists.first(where: { $0.id?.hasPrefix("UC") == true })?.id {
                    Button(name) { model.open(.artist(id)) }.font(.title3).buttonStyle(.borderless)
                } else {
                    Text(name).font(.title3).foregroundStyle(.secondary)
                }
            }
            if !details.isEmpty { Text(details).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            PlayButtons(play: play, shuffle: shuffle).padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
        .listRowSeparator(.hidden)
    }
}

struct AlbumPage: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        Loadable(id: model.session) { try await model.ytmusic.album(id) } content: { album in
            List {
                CollectionHeader(thumbnails: album.thumbnails, title: album.title, artists: album.artists,
                                 details: [album.kind, album.year].compactMap(\.self).joined(separator: " · ")) {
                    model.play(album.tracks, source: album.title)
                } shuffle: {
                    model.shuffle(album.tracks, source: album.title)
                }
                ForEach(Array(album.tracks.enumerated()), id: \.offset) { i, track in
                    SongRow(track: track, number: i + 1) { model.play(album.tracks, from: i, source: album.title) }
                }
                if let line = album.secondSubtitle {
                    Text(line).font(.footnote).foregroundStyle(.secondary).listRowSeparator(.hidden)
                }
                ForEach(album.shelves) { shelf in
                    ShelfView(shelf: shelf).listRowInsets(EdgeInsets(top: 16, leading: 0, bottom: 8, trailing: 0)).listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .toolbar {
                if let list = album.playlistId { SaveButton(id: list, title: album.title, page: album.inLibrary) }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") {
                        DownloadButton(kind: .album, id: id, title: album.title, thumbnails: album.thumbnails, tracks: album.tracks)
                        if model.canEdit {
                            Button("Add to playlist…", systemImage: "text.badge.plus") { model.addToPlaylist(album.tracks) }
                        }
                        ShareLink(item: URL(string: "https://music.youtube.com/browse/\(id)")!)
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Saves an album or someone's playlist to your library, or takes it out.
private struct SaveButton: ToolbarContent {
    @Environment(AppModel.self) private var model
    let id: String
    let title: String
    /// What the page said when it loaded.
    let page: Bool?

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            let isSaved = model.edits.isSaved(id, page: page)
            Button(isSaved ? "Remove from library" : "Add to library", systemImage: isSaved ? "checkmark" : "plus") {
                if model.canEdit { model.edits.setSaved(id, !isSaved, title: title) } else { model.isSigningIn = true }
            }
        }
    }
}

struct PlaylistPage: View {
    @Environment(AppModel.self) private var model
    let id: String

    private struct Key: Hashable { var session: Int, revision: Int }

    var body: some View {
        Loadable(id: Key(session: model.session, revision: model.edits.revisions[id] ?? 0)) {
            id == "LM" ? try await model.ytmusic.likedSongs(limit: 100) : try await model.ytmusic.playlist(id, limit: 100)
        } content: {
            PlaylistList(id: id, playlist: $0)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PlaylistList: View {
    /// One entry: the same song can be in a playlist twice.
    private struct Row: Identifiable {
        let id = UUID()
        let track: Track
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    let playlist: Playlist
    @State private var rows: [Row]
    @State private var continuation: String?
    @State private var isEditing = false
    @State private var isDeleting = false

    init(id: String, playlist: Playlist) {
        self.id = id
        self.playlist = playlist
        _rows = State(initialValue: playlist.tracks.map { Row(track: $0) })
        _continuation = State(initialValue: playlist.continuation)
    }

    private var isLiked: Bool { id == "LM" }
    private var tracks: [Track] { shown.map(\.track) }
    /// Liked music drops songs as you unlike them.
    private var shown: [Row] { isLiked ? rows.filter { !model.edits.wasUnliked($0.track) } : rows }

    var body: some View {
        List {
            CollectionHeader(thumbnails: playlist.thumbnails, title: playlist.title, artists: playlist.authors, details: playlist.secondSubtitle ?? "") {
                model.play(tracks, source: playlist.title)
            } shuffle: {
                model.shuffle(tracks, source: playlist.title)
            }
            songs
        }
        .listStyle(.plain)
        .toolbar {
            if !isLiked, !playlist.isEditable { SaveButton(id: id, title: playlist.title, page: playlist.inLibrary) }
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .sheet(isPresented: $isEditing) { PlaylistForm(mode: .edit(playlist)) }
        .confirmationDialog("Delete \(playlist.title)?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete playlist", role: .destructive) {
                Task { if (try? await model.edits.deletePlaylist(id, title: playlist.title)) != nil { dismiss() } }
            }
        } message: {
            Text("It's deleted from YouTube Music on all your devices. This can't be undone.")
        }
        // The rest of a long playlist, so Play and Shuffle cover all of it.
        .task {
            while let token = continuation, !Task.isCancelled {
                guard let page = try? await model.ytmusic.playlistMore(continuation: token) else { return }
                rows += page.items.map { Row(track: $0) }
                continuation = page.continuation
            }
        }
    }

    private var songs: some View {
        let onDelete: ((IndexSet) -> Void)? = playlist.isEditable ? { remove(at: $0) } : nil
        let onMove: ((IndexSet, Int) -> Void)? = playlist.isEditable && continuation == nil ? { move(from: $0, to: $1) } : nil
        return ForEach(shown) { row in
            SongRow(track: row.track, onRemove: removal(of: row)) { play(row) }
        }
        .onDelete(perform: onDelete)
        .onMove(perform: onMove)
    }

    private func play(_ row: Row) {
        let rows = shown
        model.play(rows.map(\.track), from: rows.firstIndex { $0.id == row.id } ?? 0, source: playlist.title)
    }

    private func removal(of row: Row) -> (() -> Void)? {
        playlist.isEditable ? { remove([row]) } : nil
    }

    private func remove(at offsets: IndexSet) { remove(offsets.map { rows[$0] }) }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            DownloadButton(kind: isLiked ? .liked : .playlist, id: id, title: playlist.title, thumbnails: playlist.thumbnails, tracks: tracks)
            if model.canEdit, !tracks.isEmpty {
                Button("Add to another playlist…", systemImage: "text.badge.plus") { model.addToPlaylist(tracks) }
            }
            if !isLiked { ShareLink(item: URL(string: "https://music.youtube.com/playlist?list=\(id)")!) }
            if playlist.isEditable {
                Divider()
                Button("Edit details…", systemImage: "pencil") { isEditing = true }
                Button("Delete playlist…", systemImage: "trash", role: .destructive) { isDeleting = true }
            }
        }
    }

    /// Changes show at once and go back if YouTube refuses.
    private func remove(_ gone: [Row]) {
        let before = rows, ids = Set(gone.map(\.id))
        withAnimation { rows.removeAll { ids.contains($0.id) } }
        Task {
            do { try await model.edits.remove(gone.map(\.track), from: id) } catch { withAnimation { rows = before } }
        }
    }

    private func move(from: IndexSet, to: Int) {
        guard let first = from.first, let entry = rows[first].track.setVideoId else { return }
        let before = rows, moved = rows[first].id
        rows.move(fromOffsets: from, toOffset: to)
        guard let now = rows.firstIndex(where: { $0.id == moved }), now != first else { return }
        let next = rows.indices.contains(now + 1) ? rows[now + 1].track.setVideoId : nil
        Task {
            do { try await model.edits.move(entry, before: next, in: id) } catch { withAnimation { rows = before } }
        }
    }
}

struct ArtistPage: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        Loadable(id: model.session) { try await model.ytmusic.artist(id) } content: { artist in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header(artist)
                    if !artist.topSongs.isEmpty { topSongs(artist) }
                    ForEach(artist.shelves) { ShelfView(shelf: $0) }
                }
                .padding(.bottom)
            }
            .ignoresSafeArea(edges: artist.banner.isEmpty ? [] : .top)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareLink(item: URL(string: "https://music.youtube.com/channel/\(id)")!) } }
    }

    private func header(_ artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let banner = artist.banner.best(atLeast: 1200) {
                Color.clear.frame(height: 320)
                    .overlay { AsyncImage(url: banner.url) { $0.resizable().scaledToFill() } placeholder: { Rectangle().fill(.quaternary) } }
                    .clipped()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artist.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        if let audience = artist.audience { Text(audience).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let channel = artist.channelId { subscribeButton(channel, artist) }
                }
                let songs = artist.topSongs.map(\.track)
                PlayButtons {
                    if let mix = artist.mix { model.play(mix, source: artist.name) } else { model.play(songs, source: artist.name) }
                } shuffle: {
                    if let target = artist.shuffle { model.play(target, source: artist.name, shuffled: true) } else { model.shuffle(songs, source: artist.name) }
                }
            }
            .padding(.horizontal)
        }
    }

    private func subscribeButton(_ channel: String, _ artist: Artist) -> some View {
        let isOn = model.edits.isSubscribed(channel, page: artist.isSubscribed)
        return Button(isOn ? "Subscribed" : "Subscribe") {
            if model.canEdit { model.edits.setSubscribed(channel, !isOn, name: artist.name) } else { model.isSigningIn = true }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(isOn ? .secondary : .accentColor)
    }

    private func topSongs(_ artist: Artist) -> some View {
        let songs = artist.topSongs.map(\.track)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Top songs").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(Array(songs.enumerated()), id: \.offset) { i, track in
                SongRow(track: track) { model.play(songs, from: i, source: artist.name) }
            }
            if let all = artist.topSongsPlaylistId {
                NavigationLink("See all", value: Route.playlist(all)).frame(minHeight: 44)
            }
        }
        .padding(.horizontal)
    }
}
