//
//  LibraryPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// Recently added, Artists, Albums and Songs (DESIGN.md → Library): a large title with
/// YouTube's sort menu on the right, then cards, or track rows for Songs.
struct LibraryPage: View {
    @Environment(\.theme) private var theme
    let model: AppModel
    let section: LibrarySection
    let title: String

    @State private var items: [SearchResult] = []
    @State private var sorts: [LibrarySort] = []
    @State private var continuation: String?
    @State private var chosenSort: LibrarySort?
    @State private var loaded = false
    @State private var failed = false
    @State private var selectedRow: Int?

    private var tracks: [Track] {
        model.settings.visible(items.compactMap { item -> Track? in
            switch item { case .song(let t), .video(let t), .episode(let t): t; default: nil }
        })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                    .padding(.horizontal, 28)
                if failed {
                    Text("Couldn't load your library. Check your connection and try again.")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 28)
                } else if loaded {
                    if section == .songs {
                        if tracks.isEmpty { emptyState } else { songList }
                    } else {
                        let cards = items.compactMap(CardModel.init)
                        if cards.isEmpty { emptyState } else { cardGrid(cards) }
                    }
                }
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .task(id: chosenSort?.title) { await load() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text(title)
                    .themeFont(30, .bold)
                Spacer()
                if !sorts.isEmpty { sortMenu }
            }
            if section == .songs, !tracks.isEmpty {
                HStack(spacing: 10) {
                    Text(songSummary)
                        .themeFont(12)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { play(from: 0) } label: { Label("Play", systemImage: "play.fill") }
                        .buttonStyle(AccentPillStyle(accent: theme.accentColor ?? .accentColor))
                    Button(action: shuffle) { Label("Shuffle", systemImage: "shuffle") }
                        .buttonStyle(AccentPillStyle(accent: theme.accentColor ?? .accentColor))
                }
            }
        }
    }

    /// YouTube's own sort entries; the selected one is the label and carries a check.
    private var sortMenu: some View {
        Menu {
            ForEach(sorts) { sort in
                Button {
                    if !sort.isSelected { chosenSort = sort }
                } label: {
                    if sort.isSelected { Label(sort.title, systemImage: "checkmark") } else { Text(sort.title) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(sorts.first(where: \.isSelected)?.title ?? "Sort")
                Image(systemName: "chevron.down").themeFont(9, .bold)
            }
            .themeFont(12, .medium)
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort")
    }

    /// "13 songs, 52 minutes".
    private var songSummary: String {
        let count = tracks.count == 1 ? "1 song" : "\(tracks.count) songs"
        let seconds = tracks.compactMap(\.duration).reduce(0, +)
        guard seconds > 0 else { return count }
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
        return [count, f.string(from: seconds)].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Content

    private func cardGrid(_ cards: [CardModel]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 200), spacing: 18, alignment: .top)],
                  alignment: .leading, spacing: 22) {
            ForEach(Array(cards.enumerated()), id: \.offset) { i, card in
                CardView(model: model, card: card, size: CGSize(width: 160, height: 160))
                    .onAppear { if i == cards.count - 1 { Task { await loadMore() } } }
            }
        }
        .padding(.horizontal, 28)
    }

    private var songList: some View {
        VStack(spacing: 0) {
            TrackListHeader()
            LazyVStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                    TrackRow(model: model, track: t, number: i + 1, isStriped: i.isMultiple(of: 2),
                             accent: theme.accentColor ?? .accentColor, isSelected: selectedRow == i) {
                        play(from: i)
                    } onSelect: {
                        selectedRow = i
                    }
                    .onAppear { if i == tracks.count - 1 { Task { await loadMore() } } }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    /// An invitation rather than an apology; Albums points at Explore's new releases.
    private var emptyState: some View {
        let (symbol, line, hint): (String, String, String) = switch section {
        case .albums: ("square.stack", "Albums you save show up here", "Use “Save to library” on any album.")
        case .artists: ("music.microphone", "Artists you save songs from show up here", "Save a song and its artist appears here.")
        case .songs: ("music.note", "Songs you save show up here", "Use “Save to library” on any song.")
        case .playlists: ("music.note.list", "Playlists you save show up here", "Save a playlist or make your own.")
        case .recent: ("clock", "What you save shows up here", "Songs, albums, artists and playlists, newest first.")
        }
        return VStack(spacing: 6) {
            Image(systemName: symbol)
                .themeFont(26)
                .foregroundStyle(.secondary)
            Text(line).themeFont(15, .medium)
            Text(hint).themeFont(12).foregroundStyle(.secondary)
            if section == .albums {
                Button("Explore new releases") { model.sidebarSelection = .explore }
                    .buttonStyle(AccentPillStyle(accent: theme.accentColor ?? .accentColor))
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    // MARK: Loading and playing

    private func load() async {
        do {
            let page = try await model.ytmusic.library(section, sort: chosenSort)
            items = page.items
            sorts = page.sorts
            continuation = page.continuation
            selectedRow = nil
            failed = false
        } catch {
            failed = true
        }
        loaded = true
    }

    private func loadMore() async {
        guard let token = continuation else { return }
        continuation = nil
        guard let page = try? await model.ytmusic.libraryMore(continuation: token) else { return }
        items += page.items
        continuation = page.continuation
    }

    private func play(from index: Int) {
        guard tracks.indices.contains(index) else { return }
        model.play(tracks, startAt: index, from: title)
    }

    private func shuffle() {
        guard !tracks.isEmpty else { return }
        model.play(tracks.shuffled(), startAt: 0, from: title)
    }
}
