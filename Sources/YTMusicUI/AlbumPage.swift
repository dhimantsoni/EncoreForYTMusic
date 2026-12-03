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
    @State private var selection: Int?
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        tint.map { ArtworkPalette.readable($0, dark: colorScheme == .dark) } ?? .accentColor
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let album {
                    CollectionHeader(thumbnails: album.thumbnails, title: album.title,
                                     owner: album.artists.map(\.name).joined(separator: ", "),
                                     onOwner: album.artists.first?.id.map { id in { model.open(.artist(id)) } },
                                     details: [album.kind, album.year, album.secondSubtitle].compactMap { $0 }.joined(separator: " • "),
                                     description: album.description, accent: accent,
                                     play: { play(from: 0) }, shuffle: shuffle, startRadio: startRadio)
                        .padding(.horizontal, 28)
                        .padding(.top, 24)
                        .padding(.bottom, 22)

                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.settings.visible(album.tracks).enumerated()), id: \.offset) { i, track in
                            TrackRow(engine: model.engine, track: track, number: i + 1,
                                     isStriped: i.isMultiple(of: 2), accent: accent, isSelected: selection == i,
                                     albumArtists: album.artists.map(\.name)) {
                                play(from: i)
                            } onSelect: {
                                selection = i
                            }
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
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .background(alignment: .top) {
            LinearGradient(colors: [Color(nsColor: tint ?? .clear).opacity(colorScheme == .dark ? 0.32 : 0.18), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 360)
                .ignoresSafeArea()
                .animation(.easeOut(duration: 0.4), value: tint)
        }
        .task(id: browseId) { await load() }
    }

    /// Year and length in small grey lines (YouTube doesn't give the label or full date).
    private func footer(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let year = album.year { Text(year) }
            if let length = album.secondSubtitle { Text(length.replacingOccurrences(of: " • ", with: ", ")) }
        }
        .font(.system(size: 12))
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
