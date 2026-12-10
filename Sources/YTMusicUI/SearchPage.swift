//
//  SearchPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// Search (DESIGN.md → Search). Results follow the sidebar's search field as you type.
/// "All" shows the top result beside the top songs, then shelves by kind; a category chip
/// shows that kind as one long list. With the field empty: recent searches, then moods.
struct SearchPage: View {
    @Environment(\.theme) private var theme
    let model: AppModel
    @Binding var text: String

    @State private var filter: SearchFilter?
    @State private var results: [SearchResult] = []
    @State private var continuation: String?
    @State private var shownQuery = ""
    @State private var failed = false
    @State private var moods: [NavigationButton] = []
    @State private var selectedRow: Int?

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static let categories: [(String, SearchFilter?)] = [
        ("All", nil), ("Songs", .songs), ("Albums", .albums), ("Artists", .artists),
        ("Playlists", .communityPlaylists), ("Videos", .videos), ("Podcasts", .podcasts),
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if query.isEmpty {
                    emptyField
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Results for “\(query)”")
                            .themeFont(30, .bold)
                            .lineLimit(1)
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(Self.categories, id: \.0) { title, f in
                                    ChipButton(title: title, isSelected: filter == f) { filter = f }
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                    .padding(.horizontal, 28)

                    if failed {
                        Text("Couldn't search right now. Check your connection and try again.")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 28)
                    } else if !results.isEmpty, shownQuery == query {
                        if filter == nil { allResults } else { categoryResults }
                    } else if shownQuery == query, results.isEmpty {
                        Text("No results for “\(query)”")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 28)
                    }
                }
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .task(id: SearchKey(query: query, filter: filter)) { await search() }
        .task { await loadMoods() }
        #if DEBUG
        .onAppear {
            // YTM_SEARCH_FILTER=songs|albums|… opens a category (design review).
            if let f = ProcessInfo.processInfo.environment["YTM_SEARCH_FILTER"] { filter = SearchFilter(rawValue: f) }
        }
        #endif
    }

    // MARK: Loading

    private struct SearchKey: Equatable {
        let query: String
        let filter: SearchFilter?
    }

    private func search() async {
        let q = query
        guard !q.isEmpty else { results = []; shownQuery = ""; return }
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        do {
            let page = try await model.ytmusic.search(q, filter: filter)
            guard !Task.isCancelled else { return }
            results = page.items.filter(shows)
            continuation = page.continuation
            shownQuery = q
            failed = false
            selectedRow = nil
        } catch {
            if !Task.isCancelled { failed = true }
            return
        }
        // Remember the search once the listener has stayed on it for a moment.
        try? await Task.sleep(for: .seconds(2))
        if !Task.isCancelled { model.addRecentSearch(q) }
    }

    /// Hidden videos and podcasts are left out, unless you searched for exactly those.
    private func shows(_ item: SearchResult) -> Bool {
        [.videos, .episodes, .podcasts].contains(filter) || model.settings.shows(item)
    }

    private func loadMore() async {
        guard let token = continuation else { return }
        continuation = nil
        guard let more = try? await model.ytmusic.searchMore(continuation: token) else { return }
        results += more.items.filter(shows)
        continuation = more.continuation
    }

    private func loadMoods() async {
        guard moods.isEmpty, let explore = try? await model.ytmusic.explore() else { return }
        moods = explore.shelves.first { !$0.title.isEmpty && !$0.buttons.isEmpty }?.buttons ?? []
    }

    // MARK: All

    @ViewBuilder private var allResults: some View {
        let top = results.first
        // Songs under the top-result card often come without artists; prefer the ones
        // that have them (the Songs section), and skip repeats.
        let allSongs = results.dropFirst().compactMap { item -> Track? in
            if case .song(let t) = item { t } else { nil }
        }
        var seen = Set<String>()
        let songs = (allSongs.filter { !$0.artists.isEmpty } + allSongs.filter { $0.artists.isEmpty })
            .filter { seen.insert($0.videoId).inserted }
        HStack(alignment: .top, spacing: 28) {
            if let top {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Top result").themeFont(20, .bold)
                    TopResultCard(model: model, item: top)
                }
            }
            if !songs.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Songs").themeFont(20, .bold)
                    VStack(spacing: 4) {
                        ForEach(Array(songs.prefix(4).enumerated()), id: \.offset) { _, t in
                            SongCell(engine: model.engine, track: t)
                        }
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
            }
        }
        .padding(.horizontal, 28)

        let rest = Array(results.dropFirst())
        ForEach(Self.shelfKinds, id: \.title) { kind in
            let items = rest.filter(kind.matches)
            if !items.isEmpty {
                ShelfView(model: model, shelf: ShelfContent(title: kind.title, items: items))
            }
        }
    }

    private struct ShelfKind {
        let title: String
        let matches: (SearchResult) -> Bool
    }

    private static let shelfKinds: [ShelfKind] = [
        ShelfKind(title: "Albums") { if case .album = $0 { true } else { false } },
        ShelfKind(title: "Artists") { if case .artist = $0 { true } else { false } },
        ShelfKind(title: "Playlists") { if case .playlist = $0 { true } else { false } },
        ShelfKind(title: "Videos") { if case .video = $0 { true } else { false } },
    ]

    // MARK: One category

    @ViewBuilder private var categoryResults: some View {
        let tracks = model.settings.visible(results.compactMap { item -> Track? in
            switch item { case .song(let t), .video(let t), .episode(let t): t; default: nil }
        })
        if filter == .songs || filter == .videos {
            VStack(spacing: 0) {
                TrackListHeader()
                LazyVStack(spacing: 0) {
                    ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                        TrackRow(model: model, track: t, number: i + 1, isStriped: i.isMultiple(of: 2),
                                 accent: theme.accentColor ?? .accentColor, isSelected: selectedRow == i) {
                            Task { try? await model.engine.playRadio(for: t) }
                        } onSelect: {
                            selectedRow = i
                        }
                        .onAppear { if i == tracks.count - 1 { Task { await loadMore() } } }
                    }
                }
                .padding(.horizontal, 16)
            }
        } else {
            let cards = results.compactMap(CardModel.init)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 18, alignment: .top)],
                      alignment: .leading, spacing: 22) {
                ForEach(Array(cards.enumerated()), id: \.offset) { i, card in
                    CardView(model: model, card: card, size: CGSize(width: 160, height: 160))
                        .onAppear { if i == cards.count - 1 { Task { await loadMore() } } }
                }
            }
            .padding(.horizontal, 28)
        }
    }

    // MARK: Empty field

    @ViewBuilder private var emptyField: some View {
        if !model.recentSearches.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .lastTextBaseline) {
                    Text("Recent searches").themeFont(20, .bold)
                    Spacer()
                    Button("Clear") { model.clearRecentSearches() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(model.recentSearches, id: \.self) { q in
                            RecentSearchPill(title: q) { text = q } remove: { model.removeRecentSearch(q) }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            .padding(.horizontal, 28)
        }
        if !moods.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Moods and genres").themeFont(20, .bold)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180, maximum: 240), spacing: 10)], spacing: 10) {
                    ForEach(moods) { MoodButton(button: $0) }
                }
            }
            .padding(.horizontal, 28)
        }
    }
}

// MARK: - Top result

/// The first result, large: artwork, name, what it is, and Play / Radio when it can play.
private struct TopResultCard: View {
    let model: AppModel
    let item: SearchResult

    var body: some View {
        if let card = CardModel(item) {
            VStack(alignment: .leading, spacing: 0) {
                CoverImage(thumbnails: card.thumbnails, size: CGSize(width: 110, height: 110),
                           cornerRadius: card.isRound ? 55 : 8)
                HStack(spacing: 6) {
                    Text(card.title)
                        .themeFont(22, .bold)
                        .lineLimit(2)
                    if card.isExplicit { ExplicitMark() }
                }
                .padding(.top, 14)
                Text([kind, card.subtitle].filter { !$0.isEmpty }.joined(separator: " · "))
                    .themeFont(13)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 3)
                buttons.padding(.top, 14)
            }
            .padding(18)
            .frame(width: 320, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.07)))
            .contentShape(Rectangle())
            .onTapGesture {
                switch item {
                case .playlist(let p): model.open(.playlist(p))
                case .album(let a): model.open(.album(a.browseId))
                case .artist(let a): model.open(.artist(a.browseId))
                default: break
                }
            }
        }
    }

    private var kind: String {
        switch item {
        case .song: "Song"
        case .video: "Video"
        case .episode: "Episode"
        case .album: "Album"
        case .artist: "Artist"
        case .playlist: "Playlist"
        case .other: ""
        }
    }

    @ViewBuilder private var buttons: some View {
        switch item {
        case .song(let t), .video(let t):
            HStack(spacing: 8) {
                Button { model.engine.play([t], source: "Search") } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(TopResultButtonStyle(filled: true))
                Button { Task { try? await model.engine.playRadio(for: t) } } label: {
                    Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                }
                .buttonStyle(TopResultButtonStyle(filled: false))
            }
        case .playlist(let p):
            Button {
                Task {
                    guard let list = try? await model.ytmusic.playlist(p.playlistId, limit: 100) else { return }
                    model.engine.play(model.settings.visible(list.tracks), source: list.title)
                }
            } label: { Label("Play", systemImage: "play.fill") }
            .buttonStyle(TopResultButtonStyle(filled: true))
        case .album(let a):
            Button {
                Task {
                    guard let album = try? await model.ytmusic.album(a.browseId) else { return }
                    model.engine.play(model.settings.visible(album.tracks), source: album.title)
                }
            } label: { Label("Play", systemImage: "play.fill") }
            .buttonStyle(TopResultButtonStyle(filled: true))
        default:
            EmptyView() // artists: the card opens their page
        }
    }
}

private struct TopResultButtonStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .themeFont(13, .semibold)
            .foregroundStyle(filled ? Color.black : .primary)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(filled ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.12))))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - Recent searches

private struct RecentSearchPill: View {
    let title: String
    let search: () -> Void
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.arrow.circlepath")
                .themeFont(11)
                .foregroundStyle(.secondary)
            Text(title)
                .themeFont(13)
                .lineLimit(1)
            Button(action: remove) {
                Image(systemName: "xmark").themeFont(9, .bold)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(hovering ? 1 : 0.5)
            .help("Remove from recent searches")
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Capsule().fill(.primary.opacity(hovering ? 0.14 : 0.09)))
        .contentShape(Capsule())
        .onHover { hovering = $0 }
        .onTapGesture(perform: search)
    }
}
