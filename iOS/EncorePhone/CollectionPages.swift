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
            .toolbar { ToolbarItem(placement: .topBarTrailing) { ShareLink(item: URL(string: "https://music.youtube.com/browse/\(id)")!) } }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlaylistPage: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        Loadable(id: model.session) { try await model.ytmusic.playlist(id, limit: 100) } content: { PlaylistList(playlist: $0) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if id != "LM" {
                    ToolbarItem(placement: .topBarTrailing) { ShareLink(item: URL(string: "https://music.youtube.com/playlist?list=\(id)")!) }
                }
            }
    }
}

private struct PlaylistList: View {
    @Environment(AppModel.self) private var model
    let playlist: Playlist
    @State private var tracks: [Track]
    @State private var continuation: String?

    init(playlist: Playlist) {
        self.playlist = playlist
        _tracks = State(initialValue: playlist.tracks)
        _continuation = State(initialValue: playlist.continuation)
    }

    var body: some View {
        List {
            CollectionHeader(thumbnails: playlist.thumbnails, title: playlist.title, artists: playlist.authors, details: playlist.secondSubtitle ?? "") {
                model.play(tracks, source: playlist.title)
            } shuffle: {
                model.shuffle(tracks, source: playlist.title)
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { i, track in
                SongRow(track: track) { model.play(tracks, from: i, source: playlist.title) }
            }
        }
        .listStyle(.plain)
        // The rest of a long playlist, so Play and Shuffle cover all of it.
        .task {
            while let token = continuation, !Task.isCancelled {
                guard let page = try? await model.ytmusic.playlistMore(continuation: token) else { return }
                tracks += page.items
                continuation = page.continuation
            }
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    if let audience = artist.audience { Text(audience).font(.subheadline).foregroundStyle(.secondary) }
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
