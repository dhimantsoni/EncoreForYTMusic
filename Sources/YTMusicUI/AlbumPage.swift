//
//  AlbumPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// An album, single or EP (DESIGN.md → Album page): the playlist header with the artist
/// as a link, numbered rows without artwork, a small footer, then YouTube's shelves.
struct AlbumPage: View {
    let model: AppModel
    let browseId: String

    @State private var album: Album?
    @State private var failed = false
    @State private var tint: NSColor?
    @State private var selection = TrackSelection()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.theme) private var theme

    private var accent: Color {
        theme.accent(artwork: tint, dark: colorScheme == .dark)
    }

    private var shown: [Track] { album.map { model.settings.visible($0.tracks) } ?? [] }

    var body: some View {
        let shown = shown
        let order = shown.indices.map(String.init)
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let album {
                    CollectionHeader(thumbnails: album.thumbnails, title: album.title,
                                     owner: album.artists.map(\.name).joined(separator: ", "),
                                     onOwner: album.artists.first?.id.map { id in { model.open(.artist(id)) } },
                                     details: [album.kind, album.year, album.secondSubtitle].compactMap { $0 }.joined(separator: " • "),
                                     description: album.description, accent: accent,
                                     play: { play(from: 0) }, shuffle: shuffle, startRadio: startRadio,
                                     inLibrary: libraryState(album), onLibrary: { toggleLibrary(album) },
                                     moreMenu: AnyView(moreMenu(album)))
                        .padding(.horizontal, 28)
                        .padding(.top, 24)
                        .padding(.bottom, 22)

                    LazyVStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { i, track in
                            let isSelected = selection.contains(order[i])
                            TrackRow(model: model, track: track, number: i + 1,
                                     isStriped: i.isMultiple(of: 2), accent: accent, isSelected: isSelected,
                                     albumArtists: album.artists.map(\.name),
                                     showsPlays: hasPlays,
                                     menuTracks: isSelected && selection.count > 1
                                        ? selection.ordered(order).compactMap { Int($0).map { shown[$0] } } : nil) {
                                play(from: i)
                            } onSelect: {
                                selection.click(order[i], in: order)
                            }
                            .id(order[i])
                        }
                    }
                    .padding(.horizontal, 16)

                    footer(album)
                        .padding(.horizontal, 28)
                        .padding(.top, 14)
                        .padding(.bottom, 30)

                    VStack(alignment: .leading, spacing: 30) {
                        ForEach(album.shelves) { ShelfView(model: model, shelf: ShelfContent($0)) }
                    }
                } else if failed {
                    Text("Couldn't load this album.")
                        .foregroundStyle(.secondary)
                        .padding(28)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(TrackListKeys(isEnabled: !model.isNowPlayingOpen) { step, extending in
            if let key = selection.move(by: step, extending: extending, in: order) {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(key) }
            }
        } onReturn: {
            if let key = selection.cursor ?? selection.ordered(order).first, let i = Int(key) { play(from: i) }
        } onSelectAll: {
            selection.selectAll(order)
        })
        }
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .background(alignment: .top) {
            PageWash(tint: tint)
        }
        .pageArtwork(album?.thumbnails)
        .task(id: browseId) { await load() }
    }

    /// Saved to your library by its audio playlist ("OLAK5uy_…"), when signed in.
    private func libraryState(_ album: Album) -> Bool? {
        guard model.isSignedIn, let id = album.playlistId, let page = album.inLibrary else { return nil }
        return model.edits.isSaved(id, page: page)
    }

    private func toggleLibrary(_ album: Album) {
        guard let id = album.playlistId, let saved = libraryState(album) else { return }
        model.setSaved(id, !saved, title: album.title)
    }

    /// Album tracks come with play counts ("31M plays"), shown in the Plays column.
    private var hasPlays: Bool { shown.contains { $0.plays != nil } }

    @ViewBuilder private func moreMenu(_ album: Album) -> some View {
        Button("Start radio", action: startRadio)
        if let saved = libraryState(album) {
            Button(saved ? "Remove from library" : "Add to library") { toggleLibrary(album) }
        }
        AddToPlaylistMenu(title: "Add all to playlist", tracks: shown, model: model)
        if model.downloads.isCollectionDownloaded(browseId) {
            Button("Remove download") { model.downloads.removeCollection(browseId) }
        } else {
            Button("Download album") {
                model.downloads.downloadCollection(id: browseId, kind: .album, title: album.title,
                                                   thumbnails: album.thumbnails, tracks: shown)
            }
        }
        Divider()
        Button(model.sidebar.isInSidebar(browseId) ? "Remove from sidebar" : "Add to sidebar") {
            model.sidebar.toggleAlbum(.init(browseId: browseId, title: album.title, thumbnails: album.thumbnails))
        }
    }

    /// Year and length in small grey lines (YouTube doesn't give the label or full date).
    private func footer(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let year = album.year { Text(year) }
            if let length = album.secondSubtitle { Text(length.replacingOccurrences(of: " • ", with: ", ")) }
        }
        .themeFont(12)
        .foregroundStyle(.secondary)
    }

    private func load() async {
        do {
            let a = try await model.ytmusic.album(browseId)
            album = a
            tint = await ArtworkLoader.shared.accent(for: a.thumbnails)
        } catch {
            failed = true
        }
    }

    private func play(from index: Int) {
        guard let album, model.settings.visible(album.tracks).indices.contains(index) else { return }
        model.play(model.settings.visible(album.tracks), startAt: index, from: album.title)
    }

    private func shuffle() {
        guard let album, !model.settings.visible(album.tracks).isEmpty else { return }
        model.play(model.settings.visible(album.tracks).shuffled(), startAt: 0, from: album.title)
    }

    private func startRadio() {
        guard let first = album?.tracks.first else { return }
        Task { try? await model.engine.playRadio(for: first) }
    }
}
