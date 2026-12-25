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
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Bindable var model: AppModel
    @State private var search = ""
    @State private var isSearching = false
    @State private var columns = NavigationSplitViewVisibility.automatic
    /// The page keeps at least this much beside the side panel (the capsule is ~680pt wide).
    private static let minPageWidth: CGFloat = 740

    private var playerBar: some View {
        MiniPlayerCapsule(engine: model.engine, isLyricsOpen: $model.isLyricsOpen,
                          isQueueOpen: $model.isQueueOpen, onExpand: openNowPlaying,
                          onPanel: { model.togglePanel(lyrics: $0) },
                          edits: model.isSignedIn ? model.edits : nil, model: model)
    }
    private static var savedSidebarWidth: CGFloat {
        let w = UserDefaults.standard.double(forKey: "sidebarWidth")
        return w >= 170 ? w : 220
    }

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(model: model, selection: $model.sidebarSelection)
                .navigationSplitViewColumnWidth(min: 170, ideal: Self.savedSidebarWidth, max: 380)
                // Remembers the width you drag the sidebar to.
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                    UserDefaults.standard.set(Double(width), forKey: "sidebarWidth")
                }
        } detail: {
            // GeometryReader gives the room the column really has (the page can't be narrower than
            // the capsule), so the panel never pushes the page past the window.
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        Group {
                            // The search field takes over the page while it's active or has text;
                            // Esc clears it and brings the page back.
                            if isSearching || !search.isEmpty {
                                SearchPage(model: model, text: $search)
                            } else {
                                page
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // A docked player bar takes its own strip, so pages scroll clear of it.
                        // At the top it sits in the title bar row; pages start below it.
                        .safeAreaInset(edge: .top, spacing: 0) {
                            if model.settings.playerBarPosition == .top {
                                Color.clear.frame(height: max(0, DockedPlayerBar.height(model.settings.playerBarSize) - geo.safeAreaInsets.top))
                            }
                        }
                        .overlay(alignment: .top) {
                            if model.settings.playerBarPosition == .top {
                                playerBar.ignoresSafeArea(.container, edges: .top)
                            }
                        }
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            if model.settings.playerBarPosition == .bottom { playerBar }
                        }
                        if model.settings.playerBarPosition == .floating {
                            playerBar
                                .padding(.horizontal, 24)
                                .padding(.bottom, 18)
                        }
                        // "Added to …" and other notices, just above the capsule.
                        NoticeView(edits: model.edits)
                            .padding(.bottom, 88)
                    }
                    // Lyrics or Playing next beside the page (the now-playing view shows its own).
                    if (model.isLyricsOpen || model.isQueueOpen) && !model.isNowPlayingOpen {
                        SidePanel(model: model, maxWidth: geo.size.width - Self.minPageWidth)
                    }
                }
                // Blurred artwork or moving colors (Settings → Appearance), behind the page and
                // the side panel, so the panel's glass takes on the page's colors.
                .backgroundPreferenceValue(PageArtworkKey.self) { art in
                    PageBackdrop(page: art, track: model.engine.currentTrack)
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.9), value: model.isLyricsOpen || model.isQueueOpen)
            }
            .frame(minWidth: model.isLyricsOpen || model.isQueueOpen ? Self.minPageWidth + SidePanel.widthRange.lowerBound : nil)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if !model.history.isEmpty && !isSearching && search.isEmpty {
                    Button { model.goBack() } label: { Image(systemName: "chevron.left") }
                        .help("Back") // ⌘[ is in the View menu
                }
            }
        }
        .searchable(text: $search, isPresented: $isSearching, placement: .sidebar, prompt: "Search")
        .onSubmit(of: .search) { model.addRecentSearch(search) }
        .onChange(of: model.searchRequest) { isSearching = true }
        // The ∞ switch in Playing next is the same setting as Settings → Autoplay.
        .onChange(of: model.engine.autoplay) { _, on in model.settings.autoplay = on }
        .modifier(HidesToolbar(hidden: model.isNowPlayingOpen || model.isKaraokeOpen))
        .onChange(of: columns, initial: true) { _, c in model.isSidebarHidden = c == .detailOnly }
        #if DEBUG
        .onAppear { // YTM_SIDEBAR=0 starts with the sidebar hidden, =1 shown
            if let v = ProcessInfo.processInfo.environment["YTM_SIDEBAR"] { columns = v == "0" ? .detailOnly : .all }
        }
        #endif
        .overlay {
            if model.isNowPlayingOpen {
                // Grows up out of the capsule at the bottom of the window.
                NowPlayingView(engine: model.engine, lyrics: model.lyrics, edits: model.isSignedIn ? model.edits : nil,
                               isLyricsOpen: $model.isLyricsOpen,
                               isQueueOpen: $model.isQueueOpen, model: model) { model.isNowPlayingOpen = false }
                    .ignoresSafeArea()
                    .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: model.isNowPlayingOpen)
        .overlay {
            if model.isKaraokeOpen {
                KaraokeView(model: model) { model.isKaraokeOpen = false }
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: model.isKaraokeOpen)
        .sheet(item: $model.playlistSheet) { mode in
            PlaylistSheet(model: model, mode: mode)
        }
        .sheet(item: $model.shareCardTrack) { track in
            ShareCardSheet(track: track, model: model)
        }
        // A theme file opened in Finder is added and chosen, and Appearance opens to show it.
        .onOpenURL { url in
            guard url.pathExtension == "encoretheme", (try? model.themes.importTheme(from: url)) != nil else { return }
            UserDefaults.standard.set("appearance", forKey: "settingsTab")
            openSettings()
        }
        // Files opened in Finder go to this window instead of opening another.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        .themed(model.themes.theme)
        .environment(\.songColumns, model.settings.songColumns)
        .environment(\.headerSize, model.settings.headerSize)
        .environment(\.lyricsLook, model.settings.lyricsLook)
        .task {
            model.themes.applyLook()
            SpaceToPlay.install(isOn: { [shortcuts = model.shortcuts] in
                !shortcuts.isRecording && shortcuts.inApp(.playPause) == Shortcut(key: "space", keyCode: 49, modifiers: [])
            }) { [engine = model.engine] in engine.togglePlayPause() }
            model.openMiniPlayer = { openWindow(id: "mini") }
            model.showMainWindow = {
                NSApp.activate()
                if !NSApp.windows.contains(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }) {
                    openWindow(id: "main")
                }
            }
            await model.load()
            #if DEBUG
            if let q = ProcessInfo.processInfo.environment["YTM_SEARCH"] { search = q }
            let debugPage = ProcessInfo.processInfo.environment["YTM_PAGE"] ?? ""
            if debugPage.hasPrefix("album:") { model.selection = .album(String(debugPage.dropFirst(6))) }
            if debugPage.hasPrefix("artist:") { model.selection = .artist(String(debugPage.dropFirst(7))) }
            let libraryPages: [String: SidebarItem] = ["library:recent": .recentlyAdded, "library:artists": .artists,
                                                       "library:albums": .albums, "library:songs": .songs, "library:downloads": .downloads]
            if let item = libraryPages[debugPage] { model.selection = item }
            if debugPage == "explore" { model.selection = .explore }
            else if let page = AppModel.debugPage { model.selection = .playlist(page) }
            if ProcessInfo.processInfo.environment["YTM_MINI"] != nil { openWindow(id: "mini") } // opens the mini player
            if let path = ProcessInfo.processInfo.environment["YTM_EXPORT"] { // writes a settings file
                do { try SettingsTransfer.export(to: URL(fileURLWithPath: path)); print("export: ok") } catch { print("export: \(error)") }
                fflush(stdout)
            }
            if let name = ProcessInfo.processInfo.environment["YTM_PROFILE"] { // switches to a profile by name
                model.profiles.switchTo(named: name)
                print("profile: now \(model.profiles.current?.name ?? "-"), theme \(model.themes.baseName), background \(model.themes.theme.background), eq \(model.settings.equalizer.isOn ? model.settings.eqPresetName : "off"), crossfade \(model.settings.crossfades)"); fflush(stdout)
            }
            if let tab = ProcessInfo.processInfo.environment["YTM_SETTINGS"] { // general | playback | account | storage
                UserDefaults.standard.set(tab, forKey: "settingsTab")
                openSettings()
            }
            await model.debugHooks()
            #endif
        }
    }

    private func openNowPlaying() {
        if model.engine.currentTrack != nil { model.isNowPlayingOpen = true }
    }

    @ViewBuilder private var page: some View {
        if !model.isSignedIn, model.selection?.needsSignIn == true {
            SignedOutPage(model: model, title: model.selection?.title ?? "")
        } else {
            signedInPage
        }
    }

    @ViewBuilder private var signedInPage: some View {
        switch model.selection {
        case .home:
            FeedPage(model: model, title: "Home") { try await model.ytmusic.home(params: $0) }
                .id("home")
        case .explore:
            FeedPage(model: model, title: "Explore") { _ in try await model.ytmusic.explore() }
                .id("explore")
        case .album(let id):
            AlbumPage(model: model, browseId: id).id("album-" + id)
        case .artist(let id):
            ArtistPage(model: model, browseId: id).id("artist-" + id)
        case .recentlyAdded:
            LibraryPage(model: model, section: .recent, title: "Recently added").id("recent")
        case .artists:
            LibraryPage(model: model, section: .artists, title: "Artists").id("artists")
        case .albums:
            LibraryPage(model: model, section: .albums, title: "Albums").id("albums")
        case .songs:
            LibraryPage(model: model, section: .songs, title: "Songs").id("songs")
        case .history:
            HistoryPage(model: model).id("history")
        case .downloads:
            DownloadsPage(model: model).id("downloads")
        case .liked:
            PlaylistPage(model: model, title: "Liked music") { try await model.ytmusic.likedSongs(limit: $0) }
                .id("liked")
        case .playlist(let p):
            PlaylistPage(model: model, title: p.title) { try await model.ytmusic.playlist(p.playlistId, limit: $0) }
                .id(p.playlistId)
        case let item?:
            PlaceholderPage(title: item.title)
        case nil:
            PlaceholderPage(title: "")
        }
    }
}

/// No title bar strip: the window title is removed and the toolbar has no background, so
/// each page and its artwork color run up to the traffic lights. The whole toolbar
/// (sidebar button) hides while the now-playing view is up (macOS 15+).
private struct HidesToolbar: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .toolbarVisibility(hidden ? .hidden : .automatic, for: .windowToolbar)
        } else {
            content
        }
    }
}

// MARK: - Sidebar

enum SidebarItem: Hashable {
    case home, explore
    case recentlyAdded, artists, albums, songs, liked, history, downloads
    case playlist(PlaylistSummary)
    /// Opened from cards and links, not listed in the sidebar.
    case album(String), artist(String)

    var title: String {
        switch self {
        case .home: "Home"
        case .explore: "Explore"
        case .recentlyAdded: "Recently added"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .liked: "Liked music"
        case .history: "History"
        case .downloads: "Downloads"
        case .playlist(let p): p.title
        case .album: "Album"
        case .artist: "Artist"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .explore: "safari"
        case .recentlyAdded: "clock"
        case .artists: "music.microphone"
        case .albums: "square.stack"
        case .songs: "music.note"
        case .liked: "heart"
        case .history: "clock.arrow.circlepath"
        case .downloads: "arrow.down.circle"
        case .playlist: "music.note.list"
        case .album: "square.stack"
        case .artist: "music.microphone"
        }
    }
}

extension SidebarItem {
    /// How Settings → Start on remembers the page ("liked", "playlist:<id>"); album and
    /// artist pages, opened from other pages, aren't remembered.
    var storageKey: String? {
        switch self {
        case .home: "home"
        case .explore: "explore"
        case .recentlyAdded: "recentlyAdded"
        case .artists: "artists"
        case .albums: "albums"
        case .songs: "songs"
        case .liked: "liked"
        case .history: "history"
        case .downloads: "downloads"
        case .playlist(let p): "playlist:" + p.playlistId
        case .album, .artist: nil
        }
    }

    /// The page for a saved key; playlists wait for the sidebar to load (see AppModel).
    init?(storageKey: String) {
        let pages: [SidebarItem] = [.home, .explore, .recentlyAdded, .artists, .albums, .songs, .liked, .history, .downloads]
        guard let page = pages.first(where: { $0.storageKey == storageKey }) else { return nil }
        self = page
    }
}

extension SidebarItem {
    /// Library pages and playlists are the listener's own; Home, Explore, albums and artists aren't.
    var needsSignIn: Bool {
        switch self {
        case .home, .explore, .album, .artist, .downloads: false
        default: true
        }
    }
}

/// A library page while signed out: what's here, and Sign in with Safari.
private struct SignedOutPage: View {
    let model: AppModel
    let title: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle")
                .themeFont(30)
                .foregroundStyle(.secondary)
            Text("Sign in to see \(title == "Liked music" ? "your liked music" : "your library")")
                .themeFont(18, .semibold)
            Text("Your library, liked songs and playlists. Home and Explore work without signing in.")
                .themeFont(13)
                .foregroundStyle(.secondary)
            SafariSignInFlow(model: model, isProminent: true)
                .padding(.top, 8)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct Sidebar: View {
    let model: AppModel
    @Binding var selection: SidebarItem?
    @State private var deleting: PlaylistSummary?

    @State private var folderPrompt: FolderPrompt?
    @State private var folderName = ""

    /// Naming a new folder (for a playlist, or empty) or renaming one.
    enum FolderPrompt: Identifiable {
        case new(PlaylistSummary?), rename(SidebarLayout.Folder)
        var id: String {
            switch self {
            case .new(let p): "new-" + (p?.playlistId ?? "")
            case .rename(let f): f.id.uuidString
            }
        }
    }

    private var store: SidebarLayoutStore { model.sidebar }
    private var layout: SidebarLayout { model.sidebar.layout }
    private var thumbSize: CGFloat {
        switch layout.iconSize {
        case .small: 15
        case .medium: 18
        case .large: 24
        }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(Array(layout.sections.enumerated()), id: \.offset) { _, section in
                switch section.group {
                case "":
                    Section { ForEach(section.entries.compactMap(\.item), id: \.self, content: row) }
                case "Library":
                    Section("Library") { ForEach(section.entries.compactMap(\.item), id: \.self, content: row) }
                default:
                    ForEach(section.entries, id: \.self, content: specialSection)
                }
            }
        }
        .listStyle(.sidebar)
        .environment(\.sidebarRowSize, layout.iconSize == .small ? .small : layout.iconSize == .large ? .large : .medium)
        .modifier(SidebarSolidity())
        .alert(folderPromptTitle, isPresented: Binding(get: { folderPrompt != nil }, set: { if !$0 { folderPrompt = nil } })) {
            TextField("Name", text: $folderName)
            Button("Cancel", role: .cancel) {}
            Button(folderPromptAction) { finishFolderPrompt() }
        }
        .alert(model.confirmation?.title ?? "", isPresented: Binding(
            get: { model.confirmation != nil }, set: { if !$0 { model.confirmation = nil } }),
               presenting: model.confirmation) { c in
            Button(c.button, role: .destructive) { c.action() }
            Button("Cancel", role: .cancel) {}
        } message: { c in
            Text(c.message)
        }
        .alert("Delete \u{201C}\(deleting?.title ?? "")\u{201D}?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's removed from YouTube Music everywhere. This can't be undone.")
        }
        .safeAreaInset(edge: .bottom) {
            if !model.isSignedIn {
                Button { selection = .recentlyAdded } label: {
                    Label("Sign in", systemImage: "person.crop.circle")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .padding(12)
            }
        }
    }

    @ViewBuilder private func row(_ item: SidebarItem) -> some View {
        if item == .liked {
            SidebarLabel(item: item)
                .tag(item)
                .contextMenu { SidebarPlaylistMenu(model: model, playlist: nil) }
        } else {
            SidebarLabel(item: item)
                .tag(item)
        }
    }

    // MARK: Sections

    @ViewBuilder private func specialSection(_ entry: SidebarLayout.Entry) -> some View {
        switch entry {
        case .yourAlbums where !layout.albums.isEmpty:
            Section("Your albums") {
                ForEach(layout.albums) { album in
                    shortcutRow(album, round: false)
                        .tag(SidebarItem.album(album.browseId))
                        .contextMenu { Button("Remove from sidebar") { store.toggleAlbum(album) } }
                }
            }
        case .yourArtists where !layout.artists.isEmpty:
            Section("Your artists") {
                ForEach(layout.artists) { artist in
                    shortcutRow(artist, round: true)
                        .tag(SidebarItem.artist(artist.browseId))
                        .contextMenu { Button("Remove from sidebar") { store.toggleArtist(artist) } }
                }
            }
        case .playlists where !model.playlists.isEmpty:
            playlistsSection
        default:
            EmptyView()
        }
    }

    private func shortcutRow(_ shortcut: SidebarLayout.Shortcut, round: Bool) -> some View {
        Label {
            Text(shortcut.title).lineLimit(1)
        } icon: {
            ThumbnailView(thumbnails: shortcut.thumbnails, size: thumbSize, cornerRadius: round ? thumbSize / 2 : 3)
        }
    }

    /// Pinned playlists, then folders, then the rest in the chosen order (DESIGN.md → Sidebar layout).
    private var playlistsSection: some View {
        let all = layout.sorted(model.playlists, lastPlayed: store.lastPlayed)
        let pinned = layout.pinned.compactMap { id in model.playlists.first { $0.playlistId == id } }
        let pinnedIds = Set(pinned.map(\.playlistId))
        let inFolders = Set(layout.folders.flatMap(\.playlistIds))
        let loose = all.filter { !pinnedIds.contains($0.playlistId) && !inFolders.contains($0.playlistId) }
        return Section {
            ForEach(pinned) { playlistRow($0) }
            ForEach(layout.folders) { folder in
                DisclosureGroup(isExpanded: folderExpanded(folder.id)) {
                    ForEach(all.filter { folder.playlistIds.contains($0.playlistId) && !pinnedIds.contains($0.playlistId) }) {
                        playlistRow($0)
                    }
                } label: {
                    Label(folder.name, systemImage: "folder")
                        .contextMenu {
                            Button("Rename folder…") { folderName = folder.name; folderPrompt = .rename(folder) }
                            Button("Delete folder") { store.deleteFolder(folder.id) }
                        }
                }
            }
            ForEach(loose) { playlistRow($0) }
                .onMove { store.moveLoose(loose.map(\.playlistId), from: $0, to: $1) }
        } header: {
            Text("Playlists")
                .contextMenu {
                    Button("New folder…") { folderName = ""; folderPrompt = .new(nil) }
                    Picker("Sort by", selection: Binding(get: { layout.sort }, set: { store.layout.sort = $0 })) {
                        Text("Manual").tag(SidebarLayout.PlaylistSort.manual)
                        Text("Name").tag(SidebarLayout.PlaylistSort.name)
                        Text("Recently played").tag(SidebarLayout.PlaylistSort.recentlyPlayed)
                    }
                }
        }
    }

    private func playlistRow(_ p: PlaylistSummary) -> some View {
        Label {
            HStack(spacing: 4) {
                Text(p.title).lineLimit(1)
                if store.isPinned(p.playlistId) {
                    Spacer(minLength: 0)
                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }
        } icon: {
            ThumbnailView(thumbnails: p.thumbnails, size: thumbSize, cornerRadius: 3)
        }
        .tag(SidebarItem.playlist(p))
        .contextMenu {
            SidebarPlaylistMenu(model: model, playlist: p, onDelete: { deleting = $0 },
                                onNewFolder: { folderName = ""; folderPrompt = .new($0) })
        }
    }

    private func folderExpanded(_ id: SidebarLayout.Folder.ID) -> Binding<Bool> {
        Binding(get: { layout.folders.first { $0.id == id }?.isExpanded ?? true },
                set: { open in
                    if let i = store.layout.folders.firstIndex(where: { $0.id == id }) { store.layout.folders[i].isExpanded = open }
                })
    }

    private var folderPromptTitle: String {
        if case .rename = folderPrompt { return "Rename folder" }
        return "New folder"
    }

    private var folderPromptAction: String {
        if case .rename = folderPrompt { return "Rename" }
        return "Create"
    }

    private func finishFolderPrompt() {
        switch folderPrompt {
        case .new(let p): store.newFolder(folderName, with: p?.playlistId)
        case .rename(let f): store.rename(f.id, to: folderName)
        case nil: break
        }
        folderPrompt = nil
    }

    /// Deletes the playlist confirmed in the alert; leaves its page if it's open.
    private func delete() {
        guard let playlist = deleting else { return }
        deleting = nil
        Task {
            guard (try? await model.edits.deletePlaylist(playlist.playlistId, title: playlist.title)) != nil else { return }
            if selection == .playlist(playlist) { selection = .home }
        }
    }
}

/// Small artwork from a thumbnail list (playlists, albums), loaded through the shared cache.
/// A sidebar item's name and symbol; the symbol takes the theme's accent (white on the selected row).
private struct SidebarLabel: View {
    let item: SidebarItem
    @Environment(\.theme) private var theme
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Label {
            Text(item.title)
        } icon: {
            if let accent = theme.accentColor, prominence != .increased {
                Image(systemName: item.symbol).foregroundStyle(accent)
            } else {
                Image(systemName: item.symbol)
            }
        }
    }
}

struct ThumbnailView: View {
    let thumbnails: [Thumbnail]
    let size: CGFloat
    let cornerRadius: CGFloat
    @State private var image: NSImage?
    @Environment(\.theme) private var theme

    var body: some View {
        let cornerRadius = theme.artworkRadius(cornerRadius, size: size)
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
                .themeFont(26, .bold)
            Text("Designed in a later step")
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
