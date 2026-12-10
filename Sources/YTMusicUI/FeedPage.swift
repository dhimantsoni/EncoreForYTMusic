//
//  FeedPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// Home and Explore (DESIGN.md → Home and Explore): a large title, Home's mood chips,
/// then shelves that scroll sideways. More shelves load as the page scrolls down.
struct FeedPage: View {
    let model: AppModel
    let title: String
    /// Loads the feed, filtered by a mood chip's params when one is picked.
    let load: (String?) async throws -> Feed

    @State private var chips: [Chip] = []
    @State private var shelves: [Shelf] = []
    @State private var continuation: String?
    @State private var selectedChip: String?
    @State private var loadingMore = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .themeFont(30, .bold)
                    if !chips.isEmpty { chipRow }
                }
                .padding(.horizontal, 28)

                if failed {
                    Text("Couldn't load \(title). Check your connection and try again.")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 28)
                }
                ForEach(shelves) { shelf in
                    ShelfView(model: model, shelf: ShelfContent(shelf))
                        .onAppear { if shelf.id == shelves.last?.id { Task { await loadMore() } } }
                }
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Stay at the top while shelves and chips arrive; without this the lazy stack
        // keeps its first row anchored and the title scrolls out of view.
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .task(id: selectedChip) { await reload() }
    }

    private var chipRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ChipButton(title: "All", isSelected: selectedChip == nil) { selectedChip = nil }
                ForEach(chips) { chip in
                    ChipButton(title: chip.title, isSelected: selectedChip == chip.params) {
                        selectedChip = selectedChip == chip.params ? nil : chip.params
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func reload() async {
        do {
            let feed = try await load(selectedChip)
            // The chip list stays the unfiltered one, so "All" and every mood stay reachable.
            if selectedChip == nil || chips.isEmpty { chips = feed.chips }
            withAnimation(.easeOut(duration: 0.2)) { shelves = feed.shelves }
            continuation = feed.continuation
            failed = false
        } catch {
            failed = shelves.isEmpty
        }
    }

    private func loadMore() async {
        guard let token = continuation, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        guard let more = try? await model.ytmusic.feedMore(continuation: token) else { return }
        continuation = more.continuation
        // Ids are "position-title" within one response; keep them unique across pages.
        let offset = shelves.count
        shelves += more.shelves.map { var s = $0; s.id = "\(offset)+\(s.id)"; return s }
    }
}

struct ChipButton: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .themeFont(13, .medium)
                .foregroundStyle(isSelected ? Color.black : .primary)
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(Capsule().fill(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.1))))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shelf

/// One shelf: its title with ‹ › arrows that page sideways, over a row of cards, a grid
/// of songs, or mood and genre buttons. The untitled Explore grid shows as four tiles.
struct ShelfView: View {
    let model: AppModel
    private let raw: ShelfContent

    init(model: AppModel, shelf: ShelfContent) {
        self.model = model
        raw = shelf
    }

    /// Without music videos or podcasts when Settings hides them.
    private var shelf: ShelfContent {
        var shelf = raw
        shelf.items = shelf.items.filter { model.settings.shows($0) }
        return shelf
    }

    @State private var firstVisible: Int?
    @State private var width: CGFloat = 800

    private var isTopTiles: Bool { shelf.title.isEmpty && !shelf.buttons.isEmpty }

    var body: some View {
        if !raw.items.isEmpty && shelf.items.isEmpty {
            // Everything in it is hidden.
        } else if isTopTiles {
            ExploreTiles(buttons: shelf.buttons)
                .padding(.horizontal, 28)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                header.padding(.horizontal, 28)
                content
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                if let strap = shelf.strapline {
                    Text(strap.uppercased())
                        .themeFont(11, .semibold)
                        .foregroundStyle(.secondary)
                }
                Text(shelf.title)
                    .themeFont(20, .bold)
            }
            Spacer()
            HStack(spacing: 4) {
                PageArrow(symbol: "chevron.left", help: "Back") { page(-1) }
                PageArrow(symbol: "chevron.right", help: "More") { page(1) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        let layout = ShelfLayout(shelf: shelf)
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                Group {
                    switch layout {
                    case .songs:
                        LazyHGrid(rows: Array(repeating: GridItem(.fixed(52), spacing: 4), count: 4), spacing: 20) {
                            ForEach(Array(playable.enumerated()), id: \.offset) { i, track in
                                SongCell(engine: model.engine, track: track).frame(width: 300).id(i)
                            }
                        }
                    case .buttons:
                        LazyHGrid(rows: Array(repeating: GridItem(.fixed(44), spacing: 10), count: 4), spacing: 10) {
                            ForEach(Array(shelf.buttons.enumerated()), id: \.offset) { i, b in
                                MoodButton(button: b).frame(width: 190).id(i)
                            }
                        }
                    case .cards(let size):
                        LazyHStack(alignment: .top, spacing: 18) {
                            ForEach(Array(shelf.items.enumerated()), id: \.offset) { i, item in
                                if let card = CardModel(item) {
                                    CardView(model: model, card: card, size: size).id(i)
                                }
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 28)
            }
            .scrollIndicators(.never)
            .scrollPosition(id: $firstVisible, anchor: .leading)
            .onChange(of: pageTarget) { _, target in
                guard let target else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.9)) { proxy.scrollTo(target, anchor: .leading) }
                pageTarget = nil
            }
        }
    }

    @State private var pageTarget: Int?

    private var playable: [Track] {
        shelf.items.compactMap {
            switch $0 { case .song(let t), .video(let t), .episode(let t): t; default: nil }
        }
    }

    /// Moves one screenful left or right.
    private func page(_ direction: Int) {
        let layout = ShelfLayout(shelf: shelf)
        let perScreen = max(1, Int((width - 56) / layout.step)) * layout.rows
        let count = layout.count(in: shelf, playable: playable.count)
        let start = firstVisible ?? 0
        pageTarget = min(max(start + direction * perScreen, 0), max(count - 1, 0))
    }
}

/// What a shelf shows. Feeds fill it from YouTube Music's shelves; Search builds its own.
struct ShelfContent {
    var title: String
    var strapline: String? = nil
    var items: [SearchResult] = []
    var buttons: [NavigationButton] = []

    init(title: String, strapline: String? = nil, items: [SearchResult] = [], buttons: [NavigationButton] = []) {
        self.title = title
        self.strapline = strapline
        self.items = items
        self.buttons = buttons
    }

    init(_ shelf: Shelf) {
        self.init(title: shelf.title, strapline: shelf.strapline, items: shelf.items, buttons: shelf.buttons)
    }

    /// Songs and videos only: shown as a grid of rows.
    var isSongList: Bool {
        !items.isEmpty && items.allSatisfy {
            switch $0 { case .song, .video, .episode: true; default: false }
        }
    }
}

/// How a shelf lays out its items, and how far one column steps sideways.
private enum ShelfLayout: Equatable {
    case songs, buttons, cards(CGSize)

    init(shelf: ShelfContent) {
        if !shelf.buttons.isEmpty { self = .buttons; return }
        if shelf.isSongList { self = .songs; return }
        let videos = shelf.items.allSatisfy { if case .video = $0 { true } else { false } }
        if videos { self = .cards(CGSize(width: 260, height: 146)); return }
        // Mixes (radio playlists) get slightly bigger cards.
        let mixes = shelf.items.allSatisfy {
            if case .playlist(let p) = $0 { p.playlistId.hasPrefix("RD") } else { false }
        }
        self = .cards(mixes ? CGSize(width: 190, height: 190) : CGSize(width: 160, height: 160))
    }

    var step: CGFloat {
        switch self {
        case .songs: 320
        case .buttons: 200
        case .cards(let size): size.width + 18
        }
    }

    var rows: Int {
        switch self {
        case .songs, .buttons: 4
        case .cards: 1
        }
    }

    func count(in shelf: ShelfContent, playable: Int) -> Int {
        switch self {
        case .songs: playable
        case .buttons: shelf.buttons.count
        case .cards: shelf.items.count
        }
    }
}

private struct PageArrow: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .themeFont(12, .semibold)
                .foregroundStyle(hovering ? .primary : .secondary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(.primary.opacity(hovering ? 0.1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Cards

/// What a card shows and does, for any item a shelf can hold.
struct CardModel {
    enum Action { case radio(Track), playlist(PlaylistSummary), album(String), artist(String), none }

    let title: String
    let subtitle: String
    let thumbnails: [Thumbnail]
    let isRound: Bool
    let isExplicit: Bool
    let action: Action

    init?(_ item: SearchResult) {
        switch item {
        case .song(let t), .video(let t), .episode(let t):
            title = t.title; subtitle = t.artistLine; thumbnails = t.thumbnails
            isRound = false; isExplicit = t.isExplicit; action = .radio(t)
        case .album(let a):
            title = a.title
            subtitle = ([a.year].compactMap { $0 } + [a.artists.map(\.name).joined(separator: ", ")])
                .filter { !$0.isEmpty }.joined(separator: " · ")
            thumbnails = a.thumbnails; isRound = false; isExplicit = a.isExplicit; action = .album(a.browseId)
        case .playlist(let p):
            title = p.title
            subtitle = p.subtitle ?? p.authors.map(\.name).joined(separator: ", ")
            thumbnails = p.thumbnails; isRound = false; isExplicit = false; action = .playlist(p)
        case .artist(let a):
            title = a.name; subtitle = a.subtitle ?? "Artist"; thumbnails = a.thumbnails
            isRound = true; isExplicit = false; action = .artist(a.browseId)
        case .other:
            return nil
        }
    }
}

struct CardView: View {
    let model: AppModel
    let card: CardModel
    let size: CGSize

    @State private var hovering = false

    var body: some View {
        // Settings → Show explicit songs off leaves explicit songs and albums out.
        if !card.isExplicit || model.settings.showsExplicit { content }
    }

    private var content: some View {
        VStack(alignment: card.isRound ? .center : .leading, spacing: 2) {
            artwork
                .padding(.bottom, 6)
            HStack(spacing: 5) {
                Text(card.title)
                    .themeFont(13, .medium)
                    .lineLimit(1)
                if card.isExplicit { ExplicitMark() }
            }
            Text(card.subtitle)
                .themeFont(12)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: size.width, alignment: card.isRound ? .center : .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .help(card.title)
        .contextMenu { sidebarMenu }
    }

    /// Albums and artists can be added to the sidebar (Your albums, Your artists).
    @ViewBuilder private var sidebarMenu: some View {
        switch card.action {
        case .album(let id):
            let shortcut = SidebarLayout.Shortcut(browseId: id, title: card.title, thumbnails: card.thumbnails)
            Button(model.sidebar.isInSidebar(id) ? "Remove from sidebar" : "Add to sidebar") { model.sidebar.toggleAlbum(shortcut) }
        case .artist(let id):
            let shortcut = SidebarLayout.Shortcut(browseId: id, title: card.title, thumbnails: card.thumbnails)
            Button(model.sidebar.isInSidebar(id) ? "Remove from sidebar" : "Add to sidebar") { model.sidebar.toggleArtist(shortcut) }
        default:
            EmptyView()
        }
    }

    private var artwork: some View {
        CoverImage(thumbnails: card.thumbnails, size: size, cornerRadius: card.isRound ? size.height / 2 : 8)
            .overlay {
                if hovering, canPlay {
                    ZStack(alignment: .bottomTrailing) {
                        Color.black.opacity(0.18)
                        Button(action: play) {
                            Image(systemName: "play.fill")
                                .themeFont(13)
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                        .padding(10)
                        .help("Play")
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private var canPlay: Bool {
        switch card.action {
        case .none, .artist: false
        default: true
        }
    }

    private func open() {
        switch card.action {
        case .playlist(let p): model.open(.playlist(p))
        case .album(let id): model.open(.album(id))
        case .artist(let id): model.open(.artist(id))
        case .radio: play()
        case .none: break
        }
    }

    private func play() {
        switch card.action {
        case .radio(let t):
            Task { try? await model.engine.playRadio(for: t) }
        case .playlist(let p):
            Task {
                guard let list = try? await model.ytmusic.playlist(p.playlistId, limit: 100) else { return }
                model.engine.play(list.tracks, continuation: nil, source: list.title)
            }
        case .album(let id):
            Task {
                guard let album = try? await model.ytmusic.album(id) else { return }
                model.engine.play(album.tracks, source: album.title)
            }
        case .artist, .none:
            break
        }
    }
}

/// Artwork of any shape from a thumbnail list (16:9 for videos, square otherwise).
struct CoverImage: View {
    let thumbnails: [Thumbnail]
    let size: CGSize
    let cornerRadius: CGFloat
    /// Which part stays in view when the image is cropped to fill (artist banners keep the top).
    var cropAlignment: Alignment = .center
    @State private var image: NSImage?
    @Environment(\.theme) private var theme

    var body: some View {
        let cornerRadius = size.width == size.height ? theme.artworkRadius(cornerRadius, size: size.width) : cornerRadius
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.quaternary)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: size.width, height: size.height, alignment: cropAlignment)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            .task(id: thumbnails.first?.url) {
                let px = Int(size.width * 2)
                guard let thumb = thumbnails.best(atLeast: px) ?? thumbnails.last else { return }
                let loaded = await ArtworkLoader.shared.image(at: thumb.resized(to: px))
                withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            }
    }
}

struct ExplicitMark: View {
    var body: some View {
        Text("E")
            .themeFont(9, .bold)
            .foregroundStyle(.secondary)
            .frame(width: 13, height: 13)
            .background(RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(.primary.opacity(0.14)))
            .accessibilityLabel("Explicit")
    }
}

// MARK: - Songs grid (Quick picks, Trending)

struct SongCell: View {
    let engine: PlayerEngine
    let track: Track
    /// Defaults to the artists; artist pages show album and plays instead.
    var subtitle: String? = nil
    @State private var hovering = false

    private var isCurrent: Bool { engine.currentTrack?.videoId == track.videoId }

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(track: track, size: 44, cornerRadius: 5)
                .overlay {
                    if hovering {
                        ZStack {
                            Color.black.opacity(0.35)
                            Image(systemName: "play.fill").themeFont(13).foregroundStyle(.white)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(track.title)
                        .themeFont(13, isCurrent ? .semibold : .regular)
                        .lineLimit(1)
                    if track.isExplicit { ExplicitMark() }
                }
                Text(subtitle ?? track.artistLine)
                    .themeFont(12)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .frame(height: 52)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(hovering ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { Task { try? await engine.playRadio(for: track) } }
        .contextMenu {
            Button("Play next") { engine.playNext([track]) }
            Button("Add to queue") { engine.addToQueue([track]) }
            Divider()
            Button("Start radio") { Task { try? await engine.playRadio(for: track) } }
        }
    }
}

// MARK: - Buttons

/// A mood or genre with YouTube's color as a stripe down its left edge.
struct MoodButton: View {
    let button: NavigationButton
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(stripe).frame(width: 5)
            Text(button.title)
                .themeFont(13, .medium)
                .lineLimit(1)
                .padding(.horizontal, 12)
            Spacer(minLength: 0)
        }
        .frame(height: 44)
        .background(.primary.opacity(hovering ? 0.12 : 0.07))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering = $0 }
        .help("\(button.title) (its page comes in a later step)")
    }

    private var stripe: Color {
        guard let c = button.stripeColor else { return .secondary }
        return Color(red: Double((c >> 16) & 0xFF) / 255, green: Double((c >> 8) & 0xFF) / 255,
                     blue: Double(c & 0xFF) / 255)
    }
}

/// The four large buttons at the top of Explore.
private struct ExploreTiles: View {
    let buttons: [NavigationButton]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(buttons.prefix(4).enumerated()), id: \.offset) { i, b in
                let style = Self.style(for: b.iconType, index: i)
                HStack(spacing: 10) {
                    Image(systemName: style.symbol)
                        .themeFont(18, .semibold)
                        .foregroundStyle(style.color)
                    Text(b.title)
                        .themeFont(14, .semibold)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(style.color.opacity(0.14)))
                .help("\(b.title) (its page comes in a later step)")
            }
        }
    }

    static func style(for icon: String?, index: Int) -> (symbol: String, color: Color) {
        switch icon {
        case "MUSIC_NEW_RELEASE": ("sparkles", .orange)
        case "TRENDING_UP", "MUSIC_CHARTS", "CHART": ("chart.line.uptrend.xyaxis", .teal)
        case "MOOD", "STICKER_EMOTICON": ("face.smiling", .purple)
        case "BROADCAST", "PODCAST", "MUSIC_PODCAST": ("mic", .green)
        default: [("sparkles", Color.orange), ("chart.line.uptrend.xyaxis", .teal),
                  ("face.smiling", .purple), ("mic", .green)][index % 4]
        }
    }
}
