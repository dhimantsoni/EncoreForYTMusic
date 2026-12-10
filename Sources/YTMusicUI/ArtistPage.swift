//
//  ArtistPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// An artist (DESIGN.md → Artist page): a wide photo banner with the name, audience,
/// Shuffle and Radio; then top songs, YouTube's shelves, and About.
struct ArtistPage: View {
    let model: AppModel
    let browseId: String

    @State private var artist: Artist?
    @State private var failed = false
    @State private var aboutExpanded = false
    @State private var width: CGFloat = 900

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if let artist {
                    banner(artist)
                    if !artist.topSongs.isEmpty { topSongs(artist) }
                    ForEach(artist.shelves) { ShelfView(model: model, shelf: ShelfContent($0)) }
                    if let about = artist.description, !about.isEmpty { aboutSection(about) }
                } else if failed {
                    Text("Couldn't load this artist.")
                        .foregroundStyle(.secondary)
                        .padding(28)
                        .padding(.top, 60)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The banner runs up under the (transparent) toolbar to the top of the window.
        .ignoresSafeArea(edges: .top)
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .pageArtwork(artist?.banner)
        .task(id: browseId) { await load() }
    }

    // MARK: Banner

    private func banner(_ artist: Artist) -> some View {
        let height = min(max(width / 2.4, 280), 420)
        return CoverImage(thumbnails: artist.banner, size: CGSize(width: width, height: height), cornerRadius: 0,
                          cropAlignment: .top)
            .overlay {
                // Fade into the page so the name reads on any photo.
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.35),
                    .init(color: Color(nsColor: .windowBackgroundColor).opacity(0.75), location: 0.8),
                    .init(color: Color(nsColor: .windowBackgroundColor), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(artist.name)
                        .themeFont(44, .bold)
                        .lineLimit(2)
                    if let audience = artist.audience {
                        Text(audience)
                            .themeFont(13)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        Button { shuffle(artist) } label: { Label("Shuffle", systemImage: "shuffle") }
                            .buttonStyle(BannerButtonStyle(filled: true))
                            .disabled(artist.shuffle == nil && artist.topSongs.isEmpty)
                        Button { radio(artist) } label: { Label("Radio", systemImage: "dot.radiowaves.left.and.right") }
                            .buttonStyle(BannerButtonStyle(filled: false))
                            .disabled(artist.mix == nil)
                        let inSidebar = model.sidebar.isInSidebar(browseId)
                        Button {
                            model.sidebar.toggleArtist(.init(browseId: browseId, title: artist.name, thumbnails: artist.banner))
                        } label: {
                            Image(systemName: inSidebar ? "checkmark" : "sidebar.left")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(BannerButtonStyle(filled: false))
                        .help(inSidebar ? "Remove from sidebar" : "Add to sidebar")
                        if model.isSignedIn, let channelId = artist.channelId, let page = artist.isSubscribed {
                            let subscribed = model.edits.isSubscribed(channelId, page: page)
                            Button {
                                model.edits.setSubscribed(channelId, !subscribed, name: artist.name)
                            } label: {
                                Label(subscribed ? "Subscribed" : "Subscribe", systemImage: subscribed ? "checkmark" : "plus")
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .buttonStyle(BannerButtonStyle(filled: false))
                            .help(subscribed ? "Unsubscribe" : "Subscribe to \(artist.name)")
                            if let subscribers = artist.subscribers {
                                Text(subscribers)
                                    .themeFont(12)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.top, 10)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 8)
            }
    }

    // MARK: Top songs

    private func topSongs(_ artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Top songs").themeFont(20, .bold)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: 20, alignment: .leading)],
                      alignment: .leading, spacing: 4) {
                ForEach(artist.topSongs) { song in
                    SongCell(engine: model.engine, track: song.track,
                             subtitle: [song.track.album?.name, song.plays].compactMap { $0 }.joined(separator: " · "))
                }
            }
        }
        .padding(.horizontal, 28)
    }

    // MARK: About

    private func aboutSection(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("About").themeFont(20, .bold)
            Text(text)
                .themeFont(13)
                .foregroundStyle(.secondary)
                .lineLimit(aboutExpanded ? nil : 3)
                .frame(maxWidth: 620, alignment: .leading)
            Button(aboutExpanded ? "Less" : "More") {
                withAnimation(.easeOut(duration: 0.2)) { aboutExpanded.toggle() }
            }
            .buttonStyle(.plain)
            .themeFont(13, .medium)
        }
        .padding(.horizontal, 28)
    }

    // MARK: Actions

    private func load() async {
        do { artist = try await model.ytmusic.artist(browseId) } catch { failed = true }
    }

    /// The artist's songs in random order (YouTube's shuffle list, or the top songs).
    private func shuffle(_ artist: Artist) {
        Task {
            if let target = artist.shuffle,
               let queue = try? await model.ytmusic.watchQueue(videoId: target.videoId, playlistId: target.playlistId) {
                model.engine.play(queue.tracks.shuffled(), source: artist.name)
            } else {
                model.engine.play(artist.topSongs.map(\.track).shuffled(), source: artist.name)
            }
        }
    }

    /// YouTube's artist mix: their songs and similar artists.
    private func radio(_ artist: Artist) {
        guard let target = artist.mix else { return }
        Task {
            guard let queue = try? await model.ytmusic.watchQueue(videoId: target.videoId, playlistId: target.playlistId)
            else { return }
            model.engine.play(queue.tracks, continuation: queue.continuation, source: "\(artist.name) radio")
        }
    }
}

private struct BannerButtonStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .themeFont(13, .semibold)
            .foregroundStyle(filled ? Color.black : .primary)
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.15))))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}
