//
//  MainWindow.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// The app's window (DESIGN.md → Window, Sidebar, Player): a sidebar on the left, the
/// selected page on the right with the capsule player floating over its bottom, and the
/// now-playing view covering everything when it's open.
public struct MainWindow: View {
    @Bindable var model: AppModel
    @State private var selection: SidebarItem? = .home
    @State private var search = ""

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        NavigationSplitView {
            Sidebar(model: model, selection: $selection)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } detail: {
            ZStack(alignment: .bottom) {
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                MiniPlayerCapsule(engine: model.engine, isLyricsOpen: $model.isLyricsOpen,
                                  isQueueOpen: $model.isQueueOpen) { openNowPlaying() }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 18)
            }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search")
        .modifier(HidesToolbar(hidden: model.isNowPlayingOpen))
        .overlay {
            if model.isNowPlayingOpen {
                // Grows up out of the capsule at the bottom of the window.
                NowPlayingView(engine: model.engine, lyrics: model.lyrics, isLyricsOpen: $model.isLyricsOpen,
                               isQueueOpen: $model.isQueueOpen) { model.isNowPlayingOpen = false }
                    .ignoresSafeArea()
                    .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: model.isNowPlayingOpen)
        .task {
            await model.load()
            #if DEBUG
            await model.debugHooks()
            #endif
        }
    }

    private func openNowPlaying() {
        if model.engine.currentTrack != nil { model.isNowPlayingOpen = true }
    }

    @ViewBuilder private var page: some View {
        switch selection {
        case .liked:
            PlaylistPage(model: model, title: "Liked music") { try await model.ytmusic.likedSongs() }
                .id("liked")
        case .playlist(let p):
            PlaylistPage(model: model, title: p.title) { try await model.ytmusic.playlist(p.playlistId) }
                .id(p.playlistId)
        case let item?:
            PlaceholderPage(title: item.title)
        case nil:
            PlaceholderPage(title: "")
        }
    }
}

/// Hides the window toolbar (sidebar button, search) while the now-playing view is up (macOS 15+).
private struct HidesToolbar: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.toolbarVisibility(hidden ? .hidden : .automatic, for: .windowToolbar)
        } else {
            content
        }
    }
}

// MARK: - Sidebar

enum SidebarItem: Hashable {
    case home, explore, radio
    case recentlyAdded, artists, albums, songs, liked
    case playlist(PlaylistSummary)

    var title: String {
        switch self {
        case .home: "Home"
        case .explore: "Explore"
        case .radio: "Radio"
        case .recentlyAdded: "Recently added"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .liked: "Liked music"
        case .playlist(let p): p.title
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .explore: "safari"
        case .radio: "dot.radiowaves.left.and.right"
        case .recentlyAdded: "clock"
        case .artists: "music.microphone"
        case .albums: "square.stack"
        case .songs: "music.note"
        case .liked: "hand.thumbsup"
        case .playlist: "music.note.list"
        }
    }
}

private struct Sidebar: View {
    let model: AppModel
    @Binding var selection: SidebarItem?

    var body: some View {
        List(selection: $selection) {
            Section {
                ForEach([SidebarItem.home, .explore, .radio], id: \.self, content: row)
            }
            Section("Library") {
                ForEach([SidebarItem.recentlyAdded, .artists, .albums, .songs, .liked], id: \.self, content: row)
            }
            if !model.playlists.isEmpty {
                Section("Playlists") {
                    ForEach(model.playlists) { p in
                        Label {
                            Text(p.title).lineLimit(1)
                        } icon: {
                            ThumbnailView(thumbnails: p.thumbnails, size: 18, cornerRadius: 3)
                        }
                        .tag(SidebarItem.playlist(p))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ item: SidebarItem) -> some View {
        Label(item.title, systemImage: item.symbol)
            .tag(item)
    }
}

/// Small artwork from a thumbnail list (playlists, albums), loaded through the shared cache.
struct ThumbnailView: View {
    let thumbnails: [Thumbnail]
    let size: CGFloat
    let cornerRadius: CGFloat
    @State private var image: NSImage?

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.quaternary)
            .overlay {
                if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: thumbnails.first?.url) {
                let px = Int(size * 2)
                guard let thumb = thumbnails.best(atLeast: px) ?? thumbnails.last else { return }
                image = await ArtworkLoader.shared.image(at: thumb.resized(to: px))
            }
    }
}

// MARK: - Pages (interim)

/// A page that isn't designed yet: just its title, so navigation can be tried.
private struct PlaceholderPage: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 26, weight: .bold))
            Text("Designed in a later step")
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Liked music and playlists as a plain list, so songs can be played while the real
/// page (large header, designed track rows) is still to come.
private struct PlaylistPage: View {
    let model: AppModel
    let title: String
    let load: () async throws -> Playlist

    @State private var tracks: [Track] = []
    @State private var failed = false

    var body: some View {
        List {
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .padding(.vertical, 8)
                .listRowSeparator(.hidden)
            if failed {
                Text("Couldn't load this playlist.").foregroundStyle(.secondary)
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                Button {
                    model.play(tracks, startAt: index, from: title)
                } label: {
                    HStack(spacing: 12) {
                        ArtworkView(track: track, size: 36, cornerRadius: 5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).lineLimit(1)
                            Text(track.artistLine).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if model.engine.currentTrack?.videoId == track.videoId {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .contentMargins(.bottom, 96, for: .scrollContent)
        .task {
            do { tracks = try await load().tracks } catch { failed = true }
        }
    }
}
