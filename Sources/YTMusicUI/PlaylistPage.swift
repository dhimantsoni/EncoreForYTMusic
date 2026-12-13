//
//  PlaylistPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// A playlist (or Liked music) as a page (DESIGN.md → Playlist page, Track rows, Library and
/// playlist management): a large header tinted from the cover, then the songs as striped rows.
struct PlaylistPage: View {
    let model: AppModel
    let title: String
    /// Loads the playlist with at most this many songs; the rest come through its continuation.
    let load: (Int) async throws -> Playlist

    @State private var playlist: Playlist?
    @State private var tracks: [Track] = []
    @State private var failed = false
    @State private var tint: NSColor?
    @State private var selection = TrackSelection()
    /// The row a dragged song would land in front of ("" for the end).
    @State private var dropTarget: String?
    @State private var confirmingDelete = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.theme) private var theme

    /// Songs loaded before the page shows; the rest follow in the background.
    private static let firstPage = 100

    /// The loaded songs, less explicit ones when Settings hides them (and, in Liked music,
    /// songs unliked since), each with its row key.
    private var rows: [(key: String, track: Track)] {
        var visible = model.settings.visible(tracks)
        if isLikedMusic { visible = visible.filter { !model.edits.wasUnliked($0) } }
        // Entries are told apart by their playlist entry id (a song can be in a playlist twice).
        return visible.enumerated().map { (key: $1.setVideoId ?? "\($0)", track: $1) }
    }
    private var shown: [Track] { rows.map(\.track) }
    private var isLikedMusic: Bool { playlist?.playlistId == "LM" }
    /// Your own playlist: songs can be removed and dragged into a new order.
    private var isEditable: Bool { playlist?.isEditable == true && model.isSignedIn }

    private var accent: Color {
        theme.accent(artwork: tint, dark: colorScheme == .dark)
    }

    var body: some View {
        let rows = rows
        let order = rows.map(\.key)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let playlist {
                        CollectionHeader(thumbnails: playlist.thumbnails, cover: isLikedMusic ? AnyView(LikedMusicCover(size: model.settings.headerSize == .compact ? 96 : 220)) : nil,
                                         title: playlist.title,
                                         owner: playlist.authors.map(\.name).joined(separator: ", "),
                                         onOwner: ownerAction(playlist),
                                         details: [playlist.subtitle, playlist.secondSubtitle].compactMap { $0 }.joined(separator: " • "),
                                         description: playlist.description, accent: accent,
                                         play: { play(from: 0) }, shuffle: shuffle, startRadio: startRadio,
                                         inLibrary: libraryState(playlist), onLibrary: { toggleLibrary(playlist) },
                                         moreMenu: AnyView(moreMenu(playlist)))
                            .padding(.horizontal, 28)
                            .padding(.top, 24)
                            .padding(.bottom, 26)
                        TrackListHeader()
                        LazyVStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.key) { index, row in
                                let isSelected = selection.contains(row.key)
                                TrackRow(model: model, track: row.track, number: index + 1,
                                         isStriped: index.isMultiple(of: 2), accent: accent,
                                         isSelected: isSelected,
                                         menuTracks: isSelected && selection.count > 1 ? selectedTracks(rows) : nil,
                                         removal: isEditable ? SongRemoval(place: .playlist) { remove($0) } : nil) {
                                    play(from: index)
                                } onSelect: {
                                    selection.click(row.key, in: order)
                                }
                                .modifier(Reorderable(enabled: isEditable, entry: row.track.setVideoId, target: $dropTarget,
                                                      accent: accent) { moved in
                                    move(moved, before: row.track.setVideoId)
                                })
                            }
                            if isEditable {
                                // Drop here to move a song to the end.
                                Color.clear
                                    .frame(height: 24)
                                    .modifier(Reorderable(enabled: true, entry: "", target: $dropTarget, accent: accent,
                                                          draggable: false) { moved in
                                        move(moved, before: nil)
                                    })
                            }
                        }
                        .padding(.horizontal, 16)
                    } else if failed {
                        Text("Couldn't load this playlist.")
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
                if let key = selection.cursor ?? selection.ordered(order).first, let i = order.firstIndex(of: key) {
                    play(from: i)
                }
            } onSelectAll: {
                selection.selectAll(order)
            })
        }
        .contentMargins(.bottom, 96, for: .scrollContent)
        .background(alignment: .top) {
            // A soft wash of the cover's color that fades out under the header.
            PageWash(tint: tint)
        }
        .pageArtwork(isLikedMusic ? nil : playlist?.thumbnails)
        .task { await loadAll() }
        .onChange(of: playlist.flatMap { model.edits.revisions[$0.playlistId] }) { _, _ in
            Task { await loadAll() }
        }
        .onChange(of: selection, initial: true) { _, _ in updateRemoveSelection() }
        .onChange(of: isEditable) { _, _ in updateRemoveSelection() }
        .onChange(of: order) { _, new in selection.keep(new) }
        .onDisappear { model.removeSelection = nil }
        .alert("Delete \u{201C}\(playlist?.title ?? title)\u{201D}?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: deletePlaylist)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's removed from YouTube Music everywhere. This can't be undone.")
        }
    }

    // MARK: Header

    /// Someone else's playlist can be saved to your library; yours and Liked music can't.
    private func libraryState(_ playlist: Playlist) -> Bool? {
        guard model.isSignedIn, let page = playlist.inLibrary else { return nil }
        return model.edits.isSaved(playlist.playlistId, page: page)
    }

    private func toggleLibrary(_ playlist: Playlist) {
        guard let saved = libraryState(playlist) else { return }
        model.setSaved(playlist.playlistId, !saved, title: playlist.title)
    }

    @ViewBuilder private func moreMenu(_ playlist: Playlist) -> some View {
        Button("Start radio", action: startRadio)
        if let saved = libraryState(playlist) {
            Button(saved ? "Remove from library" : "Add to library") { toggleLibrary(playlist) }
        }
        AddToPlaylistMenu(title: "Add all to playlist", tracks: shown, model: model, excluding: playlist.playlistId)
        Divider()
        if model.downloads.isCollectionDownloaded(playlist.playlistId) {
            Button("Remove download") { model.downloads.removeCollection(playlist.playlistId) }
        } else {
            Button(isLikedMusic ? "Download liked music" : "Download playlist") {
                model.downloads.downloadCollection(id: playlist.playlistId, kind: isLikedMusic ? .liked : .playlist,
                                                   title: playlist.title, thumbnails: playlist.thumbnails, tracks: shown)
            }
        }
        if isEditable {
            Divider()
            Button("Edit details…") {
                model.playlistSheet = .edit(PlaylistDraft(playlistId: playlist.playlistId, title: playlist.title,
                                                          description: playlist.description ?? "",
                                                          privacy: playlist.privacy ?? .private))
            }
            Button("Delete playlist…") { confirmingDelete = true }
        }
    }

    private func deletePlaylist() {
        guard let playlist else { return }
        Task {
            guard (try? await model.edits.deletePlaylist(playlist.playlistId, title: playlist.title)) != nil else { return }
            if model.history.isEmpty { model.open(.home) } else { model.goBack() }
        }
    }

    // MARK: Loading and playing

    private func loadAll() async {
        do {
            let first = try await load(Self.firstPage)
            playlist = first
            tracks = first.tracks
            // Liked music takes the heart's red, as its cover does.
            tint = first.playlistId == "LM" ? NSColor(HeartButton.red) : await ArtworkLoader.shared.accent(for: first.thumbnails)
            var token = first.continuation
            while let t = token, !Task.isCancelled {
                guard let page = try? await model.ytmusic.playlistMore(continuation: t) else { break }
                tracks += page.items
                token = page.continuation
            }
        } catch {
            failed = true
        }
    }

    private func play(from index: Int) {
        guard shown.indices.contains(index) else { return }
        if let id = playlist?.playlistId { model.sidebar.notePlayed(id) }
        model.play(shown, startAt: index, from: playlist?.title ?? title)
    }

    private func shuffle() {
        guard !shown.isEmpty else { return }
        if let id = playlist?.playlistId { model.sidebar.notePlayed(id) }
        model.play(shown.shuffled(), startAt: 0, from: playlist?.title ?? title)
    }

    private func startRadio() {
        guard let first = shown.first else { return }
        Task { try? await model.engine.playRadio(for: first) }
    }

    /// Owners that are artists (channel ids "UC…") open their artist page.
    private func ownerAction(_ playlist: Playlist) -> (() -> Void)? {
        guard let id = playlist.authors.first?.id, id.hasPrefix("UC") else { return nil }
        return { model.open(.artist(id)) }
    }

    // MARK: Editing your playlist

    private func selectedTracks(_ rows: [(key: String, track: Track)]) -> [Track] {
        rows.filter { selection.contains($0.key) }.map(\.track)
    }

    private func updateRemoveSelection() {
        let selected = selectedTracks(rows)
        guard isEditable, !selected.isEmpty else {
            model.removeSelection = nil
            return
        }
        let label = SongRemoval(place: .playlist) { _ in }.label(selected.count)
        model.removeSelection = SelectionRemoval(label: label) { remove(selected) }
    }

    /// Takes the songs out of the page at once and out of the playlist on YouTube Music,
    /// putting them back if YouTube refuses.
    private func remove(_ removed: [Track]) {
        guard let playlist else { return }
        let what = removed.count == 1 ? "\u{201C}\(removed[0].title)\u{201D}" : "\(removed.count) songs"
        model.confirm("Remove \(what) from \u{201C}\(playlist.title)\u{201D}?",
                      message: "They're removed from the playlist on YouTube Music too.", button: "Remove",
                      if: model.settings.asksBeforeRemovingSongs) { removeNow(removed) }
    }

    private func removeNow(_ removed: [Track]) {
        guard let playlist else { return }
        let entries = Set(removed.compactMap(\.setVideoId))
        guard !entries.isEmpty else { return }
        let before = tracks
        tracks.removeAll { $0.setVideoId.map(entries.contains) ?? false }
        Task {
            do {
                try await model.edits.remove(removed, from: playlist.playlistId)
            } catch {
                tracks = before
            }
        }
    }

    /// Moves a dragged entry in front of `successor` (or to the end).
    private func move(_ moved: String, before successor: String?) {
        guard let playlist, moved != successor,
              let from = tracks.firstIndex(where: { $0.setVideoId == moved }) else { return }
        let before = tracks
        let item = tracks.remove(at: from)
        let to = successor.flatMap { s in tracks.firstIndex { $0.setVideoId == s } } ?? tracks.count
        tracks.insert(item, at: to)
        guard tracks != before else { return }
        // YouTube wants the entry that follows it now (none at the end).
        let next = to + 1 < tracks.count ? tracks[to + 1].setVideoId : nil
        Task {
            do {
                try await model.edits.move(moved, before: next, in: playlist.playlistId)
            } catch {
                tracks = before
            }
        }
    }
}

// MARK: - Header

/// Liked music's cover: a white heart on the like button's red, instead of YouTube's
/// thumbs up, so likes look the same everywhere in Encore.
struct LikedMusicCover: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.045, style: .continuous)
            .fill(LinearGradient(colors: [HeartButton.red, Color(red: 0.78, green: 0.1, blue: 0.32)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Image(systemName: "heart.fill")
                    .themeFont(size * 0.42, .semibold)
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
    }
}

/// The large header of a playlist or album: cover, title, owner in the accent (a link
/// when it's an artist), details, description, and Play / Shuffle / "…".
struct CollectionHeader: View {
    let thumbnails: [Thumbnail]
    /// Drawn instead of YouTube's cover (Liked music's heart).
    var cover: AnyView? = nil
    let title: String
    let owner: String
    var onOwner: (() -> Void)?
    /// YouTube's "•"-separated subtitle lines, shown with "·".
    let details: String
    let description: String?
    let accent: Color
    let play: () -> Void
    let shuffle: () -> Void
    let startRadio: () -> Void
    /// Whether it's in your library (signed in, when YouTube lets it be saved), and the + / ✓ button's action.
    var inLibrary: Bool? = nil
    var onLibrary: (() -> Void)? = nil
    /// The "…" menu's items, when there's more than Start radio.
    var moreMenu: AnyView? = nil

    @Environment(\.headerSize) private var size
    private var compact: Bool { size == .compact }

    var body: some View {
        HStack(alignment: compact ? .center : .bottom, spacing: compact ? 18 : 24) {
            Group {
                if let cover {
                    cover
                } else {
                    ThumbnailView(thumbnails: thumbnails, size: compact ? 96 : 220, cornerRadius: compact ? 6 : 10)
                }
            }
                .artworkShadow(color: .black.opacity(0.28), radius: compact ? 8 : 14, y: compact ? 3 : 6)

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .themeFont(compact ? 22 : 30, .bold)
                    .lineLimit(compact ? 1 : 2)
                if !owner.isEmpty {
                    Button { onOwner?() } label: {
                        Text(owner)
                            .themeFont(compact ? 14 : 18, .medium)
                            .foregroundStyle(accent)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .disabled(onOwner == nil)
                    .help(onOwner == nil ? "" : "Go to \(owner)")
                    .padding(.top, 2)
                }
                if !shownDetails.isEmpty {
                    Text(shownDetails)
                        .themeFont(12)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
                if !compact, let description, !description.isEmpty {
                    Text(description)
                        .themeFont(13)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: 460, alignment: .leading)
                        .padding(.top, 8)
                }
                HStack(spacing: 10) {
                    Button(action: play) { Label("Play", systemImage: "play.fill") }
                        .buttonStyle(AccentPillStyle(accent: accent))
                    Button(action: shuffle) { Label("Shuffle", systemImage: "shuffle") }
                        .buttonStyle(AccentPillStyle(accent: accent))
                    if let inLibrary, let onLibrary {
                        Button(action: onLibrary) {
                            Image(systemName: inLibrary ? "checkmark" : "plus")
                                .themeFont(13, .semibold)
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(.primary.opacity(0.1)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(inLibrary ? "Remove from library" : "Add to library")
                        .accessibilityLabel(inLibrary ? "Remove from library" : "Add to library")
                    }
                    Menu {
                        if let moreMenu {
                            moreMenu
                        } else {
                            Button("Start radio", action: startRadio)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .themeFont(13, .semibold)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.primary.opacity(0.1)))
                            .contentShape(Circle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("More")
                }
                .padding(.top, compact ? 10 : 16)
            }
            Spacer(minLength: 0)
        }
    }

    /// "Playlist · 2026 · 52 songs · 3 hours, 23 minutes".
    private var shownDetails: String {
        details.replacingOccurrences(of: " • ", with: " · ")
    }
}

/// Filled accent buttons for Play and Shuffle; the label is dark enough to read on the accent.
struct AccentPillStyle: ButtonStyle {
    let accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .themeFont(13, .semibold)
            .foregroundStyle(.black.opacity(0.82))
            .padding(.horizontal, 18)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(accent))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}

// MARK: - Track list

/// Song, artist and album share the width 2.2 : 1.4 : 1.4; the other columns (number,
/// artwork, heart, time, "…") are fixed.
/// Album pages drop the artwork and album columns (song and artist share 2.6 : 1.4).
struct TrackColumns: Layout {
    var albumStyle = false
    /// The optional columns you chose (Settings → Layout); Plays needs `showsPlays` too.
    var columns: Set<SongColumn> = Set(SongColumn.allCases)
    /// Whether this list has play counts (album pages).
    var showsPlays = false
    let spacing: CGFloat = 12

    // Number, artwork, song, artist, album, plays, heart, time, "…".
    private var fixed: [CGFloat] {
        [26, albumStyle ? 0 : 28, 0, 0, 0, showsPlays && columns.contains(.plays) ? 84 : 0, 20,
         columns.contains(.time) ? 54 : 0, 20]
    }
    private var weights: [CGFloat] {
        [0, 0, albumStyle ? 2.6 : 2.2, columns.contains(.artist) ? 1.4 : 0,
         !albumStyle && columns.contains(.album) ? 1.4 : 0, 0, 0, 0, 0]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 600, height: 40)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let shown = zip(fixed, weights).filter { $0 > 0 || $1 > 0 }.count
        let flexible = bounds.width - fixed.reduce(0, +) - spacing * CGFloat(shown - 1)
        let total = weights.reduce(0, +)
        var x = bounds.minX
        for (i, view) in subviews.enumerated() where i < fixed.count {
            let w = fixed[i] + max(flexible, 0) * weights[i] / total
            // Hidden columns take no width and no gap.
            guard w > 0 else {
                view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .zero)
                continue
            }
            let size = view.sizeThatFits(ProposedViewSize(width: w, height: bounds.height))
            let align: CGFloat = [0, 5, 7].contains(i) ? w - size.width : 0   // number, plays and time sit right
            view.place(at: CGPoint(x: x + align, y: bounds.midY), anchor: .leading,
                       proposal: ProposedViewSize(width: w, height: size.height))
            x += w + spacing
        }
    }
}

struct TrackListHeader: View {
    var showsPlays = false
    @Environment(\.songColumns) private var columns

    var body: some View {
        TrackColumns(columns: columns, showsPlays: showsPlays) {
            Color.clear.frame(width: 0)
            Color.clear.frame(width: 0)
            Text("Song")
            Text(columns.contains(.artist) ? "Artist" : "")
            Text(columns.contains(.album) ? "Album" : "")
            Text(showsPlays && columns.contains(.plays) ? "Plays" : "")
            Color.clear.frame(width: 0)
            Text(columns.contains(.time) ? "Time" : "")
            Color.clear.frame(width: 0)
        }
        .themeFont(11, .medium)
        .foregroundStyle(.secondary)
        .frame(height: 26)
        .padding(.horizontal, 26)
        .padding(.bottom, 4)
        .contentShape(Rectangle())
        .contextMenu {
            if let settings = AppModel.current?.settings {
                Section("Columns") { SongColumnToggles(settings: settings) }
            }
        }
    }
}

struct TrackRow: View {
    let model: AppModel
    let track: Track
    let number: Int
    let isStriped: Bool
    let accent: Color
    let isSelected: Bool
    /// On album pages: the album's artists. Hides artwork and album, and shows a song's
    /// artists only when they differ (features).
    var albumArtists: [String]? = nil
    /// Whether the list has a Plays column (album pages).
    var showsPlays = false
    /// When this row is one of several selected: those songs, for its menu.
    var menuTracks: [Track]? = nil
    /// Remove from this playlist (your own) or from history.
    var removal: SongRemoval? = nil
    let onPlay: () -> Void
    let onSelect: () -> Void

    @State private var hovering = false
    @Environment(\.songColumns) private var columns

    private var engine: PlayerEngine { model.engine }

    private var isCurrent: Bool { engine.currentTrack?.videoId == track.videoId }

    private var artistText: String {
        guard let albumArtists else { return track.artistLine }
        return track.artists.map(\.name) == albumArtists ? "" : track.artistLine
    }

    var body: some View {
        TrackColumns(albumStyle: albumArtists != nil, columns: columns, showsPlays: showsPlays) {
            leading
            if albumArtists == nil { ArtworkView(track: track, size: 28, cornerRadius: 4) } else { Color.clear.frame(width: 0) }
            HStack(spacing: 5) {
                Text(track.title)
                    .foregroundStyle(isCurrent ? accent : .primary)
                    .fontWeight(isCurrent ? .semibold : .regular)
                    .lineLimit(1)
                if track.isExplicit { ExplicitBadge() }
                DownloadMark(state: model.downloads.state(track.videoId))
            }
            Text(columns.contains(.artist) ? artistText : "").foregroundStyle(.secondary).lineLimit(1)
            Text(albumArtists == nil && columns.contains(.album) ? track.album?.name ?? "" : "")
                .foregroundStyle(.secondary).lineLimit(1)
            Text(showsPlays && columns.contains(.plays) ? track.plays ?? "" : "")
                .themeFont(12).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            if model.isSignedIn {
                HeartButton(track: track, edits: model.edits, size: 12, showsEmpty: hovering)
            } else {
                Color.clear.frame(width: 0)
            }
            Text(columns.contains(.time) ? track.duration.map(ProgressBar.format) ?? "" : "")
                .themeFont(12).monospacedDigit()
                .foregroundStyle(.secondary)
            moreMenu.opacity(hovering ? 1 : 0)
        }
        .themeFont(13)
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(background))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) {
            // Settings → Playback → Double-click a song.
            if model.settings.doubleClick == .song {
                model.play([track], startAt: 0, from: track.title)
            } else {
                onPlay()
            }
        }
        .simultaneousGesture(TapGesture().onEnded(onSelect))
        .contextMenu { menuItems }
    }

    private var background: Color {
        if isSelected { return .primary.opacity(0.13) }
        if hovering { return .primary.opacity(0.08) }
        return isStriped ? .primary.opacity(0.035) : .clear
    }

    /// The number, a play button on hover, or the bars for the playing song.
    @ViewBuilder private var leading: some View {
        if isCurrent && !hovering {
            EqualizerBars(isPlaying: engine.isPlaying, color: accent)
        } else if hovering {
            Button(action: onPlay) {
                Image(systemName: "play.fill").themeFont(11)
            }
            .buttonStyle(.plain)
            .help("Play")
        } else {
            Text("\(number)")
                .themeFont(12).monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }

    private var moreMenu: some View {
        Menu { menuItems } label: {
            Image(systemName: "ellipsis").themeFont(12, .semibold)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    private var menuItems: some View {
        SongMenuItems(tracks: menuTracks ?? [track], model: model, removal: removal)
    }
}

/// A small "E" for explicit songs.
struct ExplicitBadge: View {
    var body: some View {
        Text("E")
            .themeFont(9, .bold)
            .foregroundStyle(.secondary)
            .frame(width: 13, height: 13)
            .background(RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(.primary.opacity(0.14)))
            .accessibilityLabel("Explicit")
    }
}

/// Three bars that bounce while the song plays and rest while it's paused.
struct EqualizerBars: View {
    let isPlaying: Bool
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3) { i in
                    let level = isPlaying ? 0.3 + 0.7 * abs(sin(t * (3.1 + Double(i) * 1.3) + Double(i))) : [0.45, 0.8, 0.6][i]
                    Capsule().fill(color).frame(width: 2.5, height: 12 * level)
                }
            }
            .frame(width: 14, height: 12, alignment: .bottom)
        }
        .accessibilityLabel(isPlaying ? "Playing" : "Paused")
    }
}

/// Your own playlist's rows: drag one onto another to move it in front of it. The row it
/// would land in front of shows a line along its top.
private struct Reorderable: ViewModifier {
    let enabled: Bool
    /// The row's playlist entry (`setVideoId`); "" for the drop zone after the last row.
    let entry: String?
    @Binding var target: String?
    let accent: Color
    var draggable = true
    let onDrop: (String) -> Void

    func body(content: Content) -> some View {
        if enabled, let entry {
            let droppable = content
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(accent)
                        .frame(height: 2)
                        .opacity(target == entry ? 1 : 0)
                        .offset(y: -1)
                        .allowsHitTesting(false)
                }
                .dropDestination(for: String.self) { items, _ in
                    target = nil
                    guard let moved = items.first, !moved.isEmpty else { return false }
                    onDrop(moved)
                    return true
                } isTargeted: { inside in
                    if inside { target = entry } else if target == entry { target = nil }
                }
            if draggable {
                droppable.draggable(entry) { DragPreview() }
            } else {
                droppable
            }
        } else {
            content
        }
    }
}

/// What follows the pointer while dragging a row.
private struct DragPreview: View {
    var body: some View {
        Image(systemName: "music.note")
            .themeFont(14, .semibold)
            .frame(width: 32, height: 32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
