//
//  AppModel.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import Foundation
import PlayerKit
import YTMusicKit

/// Everything the app shares: the signed-in YouTube Music client, the player, lyrics,
/// and the library lists the sidebar shows.
@MainActor @Observable
public final class AppModel {
    public let ytmusic: YTMusic
    public let engine: PlayerEngine
    public let lyrics: LyricsStore
    /// Likes and playlist changes.
    public let edits: LibraryEdits
    /// Songs saved for offline listening (Library → Downloads).
    public let downloads: DownloadStore
    /// Songs for the New playlist sheet, while it's open.
    /// New playlist… or Edit details…, while its sheet is up.
    public var playlistSheet: PlaylistSheetMode?
    /// ⋯ → Share card…: the song a share card is being made for.
    public var shareCardTrack: Track?
    /// Set by a page while songs it can remove are selected (your playlist, History):
    /// Song → Remove… (Delete).
    public var removeSelection: SelectionRemoval?
    public let settings: AppSettings
    /// The running app's model, for Siri and Shortcuts (App Intents run in the app's process).
    public private(set) static weak var current: AppModel?
    @ObservationIgnored private var playReporter: PlayReporter?
    @ObservationIgnored var playbackBehaviour: PlaybackBehaviour?
    @ObservationIgnored var discord: DiscordPresence?
    /// Stops playback later (Controls → Sleep timer).
    @ObservationIgnored public private(set) lazy var sleepTimer = SleepTimer(engine: engine) { [weak self] in
        self?.settings.sleepFadesOut ?? true
    }
    /// Profiles (Settings → Profiles): switching re-reads the settings and the theme.
    public let profiles = ProfileStore()
    /// Your keyboard shortcuts (Settings → Shortcuts).
    public let shortcuts = ShortcutStore()
    @ObservationIgnored private var hotKeys: GlobalHotKeys?
    /// Set by the window: opens the mini player, and brings the main window forward.
    @ObservationIgnored var openMiniPlayer: (() -> Void)?
    @ObservationIgnored var showMainWindow: (() -> Void)?

    /// A question shown before something is removed (Settings → General → Ask before).
    struct Confirmation: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let button: String
        let action: () -> Void
    }
    var confirmation: Confirmation?

    /// Runs `action`, first asking `title` when `ask` is on.
    func confirm(_ title: String, message: String, button: String, if ask: Bool, action: @escaping () -> Void) {
        if ask { confirmation = Confirmation(title: title, message: message, button: button, action: action) } else { action() }
    }

    /// Adds a playlist or album to your library, or takes it out (asking first, if Settings says to).
    func setSaved(_ id: String, _ save: Bool, title: String) {
        confirm("Remove \u{201C}\(title)\u{201D} from your library?",
                message: "You can add it back any time.", button: "Remove",
                if: !save && settings.asksBeforeRemovingFromLibrary) {
            self.edits.setSaved(id, save, title: title)
        }
    }
    /// Encore's own updates (Sparkle).
    public let updater = AppUpdater()
    /// The look (Settings → Appearance).
    public let themes = ThemeStore()
    /// The sidebar's order, folders and sections (Settings → Layout).
    public let sidebar = SidebarLayoutStore()
    /// Where the sign-in comes from (Safari, or one saved by ytm-cli).
    let signIn: SignInStore
    /// Bumped when the sign-in changes, so views asking `isSignedIn` update.
    private(set) var signInChanges = 0
    public var isSignedIn: Bool { _ = signInChanges; return ytmusic.isAuthenticated }

    /// The listener's playlists, for the sidebar (Liked Music has its own item).
    public private(set) var playlists: [PlaylistSummary] = []

    /// Whether the now-playing view covers the window.
    public var isNowPlayingOpen = false
    /// View → Karaoke: the lyrics big across the whole window.
    public var isKaraokeOpen = false

    /// Karaoke is only for songs whose lyrics are timed word by word.
    var hasWordLyrics: Bool {
        guard let track = engine.currentTrack, case .timed(let lyrics) = lyrics.status(for: track.videoId) else { return false }
        return lyrics.isWordTimed
    }
    /// The sidebar is collapsed, so the window's buttons sit over the page's title row.
    var isSidebarHidden = false
    public var isLyricsOpen = false
    public var isQueueOpen = false

    /// Shows Lyrics (`true`) or Playing next (`false`) beside the page, or in the now-playing
    /// view when that's open; choosing the open one closes it (capsule buttons, View menu).
    public func togglePanel(lyrics: Bool) {
        if lyrics {
            isLyricsOpen.toggle()
            if isLyricsOpen { isQueueOpen = false }
        } else {
            isQueueOpen.toggle()
            if isQueueOpen { isLyricsOpen = false }
        }
    }

    /// The page the window shows; set from the sidebar, or by cards that open a page.
    var selection: SidebarItem? = .home {
        didSet { if let key = selection?.storageKey { settings.lastPageKey = key } }
    }
    /// Pages opened from other pages, for the back button. The sidebar starts afresh.
    private(set) var history: [SidebarItem] = []

    func open(_ item: SidebarItem) {
        guard item != selection else { return }
        if let selection { history.append(selection) }
        selection = item
    }

    func goBack() {
        guard let previous = history.popLast() else { return }
        selection = previous
    }

    /// For the sidebar: picking a row starts a new trail.
    var sidebarSelection: SidebarItem? {
        get { selection }
        set { history = []; selection = newValue }
    }

    /// Bumped by View → Search (⌘F); the window then activates the search field.
    var searchRequest = 0

    /// The page that started the current queue, for Controls → Go to current song.
    private var playingFrom: (source: String, page: SidebarItem)?
    var playingFromPage: SidebarItem? {
        guard let playingFrom, engine.source == playingFrom.source else { return nil }
        return playingFrom.page
    }

    /// The last searches, newest first (kept on this Mac only).
    private(set) var recentSearches: [String] = UserDefaults.standard.stringArray(forKey: "recentSearches") ?? []

    func addRecentSearch(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard settings.keepsRecentSearches, q.count > 1 else { return }
        recentSearches = Array(([q] + recentSearches.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(10))
        UserDefaults.standard.set(recentSearches, forKey: "recentSearches")
    }

    func removeRecentSearch(_ query: String) {
        recentSearches.removeAll { $0 == query }
        UserDefaults.standard.set(recentSearches, forKey: "recentSearches")
    }

    func clearRecentSearches() {
        recentSearches = []
        UserDefaults.standard.set(recentSearches, forKey: "recentSearches")
    }

    /// Where `ytm-cli login` saves the browser session.
    nonisolated static let supportFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Encore")

    public init() {
        let store = SignInStore(folder: Self.supportFolder)
        signIn = store
        let ytmusic = YTMusic(authProvider: { store.auth() })
        self.ytmusic = ytmusic
        // The player JavaScript the native resolver solves YouTube's challenges with.
        let playerCache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Encore/Player")
        let downloads = DownloadStore()
        self.downloads = downloads
        let downloadFiles = downloads.files
        let makeResolver: (Bool) -> any StreamResolver = { high in
            let status = store.status
            let tool = Tools.ytdlp?.url // bundled, updated from Settings, or installed
            let saved = status == .saved ? store.auth().flatMap { auth in
                store.savedCookiesFile.flatMap { try? YTDLPResolver(auth: auth, cookiesFile: $0, executable: tool) }
            } : nil
            var fallback: any StreamResolver = MissingToolResolver()
            if var resolver = saved ?? (try? YTDLPResolver(executable: tool)) {
                resolver.extraArguments = Tools.runtimeArguments
                // Safari's own cookies, read by yt-dlp each time, so they're never stale.
                if status == .safari { resolver.extraArguments += ["--cookies-from-browser", "safari"] }
                if !high { resolver.format = "140/bestaudio[ext=m4a]/bestaudio" }
                fallback = resolver
            }
            // Signed in with Premium, Encore asks YouTube for the stream itself; yt-dlp takes
            // over when it can't (signed out, no Premium, or YouTube changed something).
            // Downloaded songs play from their files; the rest stream.
            return OfflineResolver(files: downloadFiles, fallback:
                NativeResolver(ytmusic: ytmusic, fallback: fallback, itags: high ? [141, 140] : [140],
                               cacheFolder: playerCache))
        }
        engine = PlayerEngine(streams: StreamCache(resolver: makeResolver(true)), ytmusic: ytmusic)
        downloads.attach(streams: engine.streams)
        // New songs in downloaded playlists and albums, once Encore has settled in.
        Task { try? await Task.sleep(for: .seconds(8)); await downloads.sync(using: ytmusic) }
        lyrics = LyricsStore(ytmusic: ytmusic)
        edits = LibraryEdits(ytmusic: ytmusic)
        settings = AppSettings(engine: engine, makeResolver: makeResolver)
        if let key = startPageKey, let item = SidebarItem(storageKey: key) {
            selection = item
        }
        edits.onPlaylistsChanged = { [weak self] isCurrent in Task { await self?.reloadPlaylists(until: isCurrent) } }
        let reporter = PlayReporter(engine: engine, ytmusic: ytmusic) { [settings] in settings.addsPlaysToHistory }
        playReporter = reporter
        let behaviour = PlaybackBehaviour(engine: engine, settings: settings, edits: edits)
        playbackBehaviour = behaviour
        discord = DiscordPresence(engine: engine)
        let settings = settings, sleepTimer = sleepTimer
        profiles.reloadAll = { [weak self] in
            self?.settings.reload()
            self?.themes.reload()
        }
        engine.onTrackChange = { [weak self] track in
            reporter.songStarted(track); behaviour.songChanged(track)
            settings.applySpeed(); sleepTimer.songChanged()
            // Fetched up front so View → Karaoke knows whether the song has word-by-word lyrics.
            if let track, let self { Task { await self.lyrics.load(track, duration: nil) } }
        }
        Self.current = self
        if ProcessInfo.processInfo.environment["YTM_PLAY"] == nil { behaviour.restore() }
        let hotKeys = GlobalHotKeys { [weak self] in self?.perform($0) }
        self.hotKeys = hotKeys
        shortcuts.onGlobalChange = { [weak self] in
            guard let self else { return }
            hotKeys.register(shortcuts.globalShortcuts)
        }
        hotKeys.register(shortcuts.globalShortcuts)
    }

    /// The page chosen in Settings → General → Start on (the last page shown, for "last").
    private var startPageKey: String? {
        settings.startPage == "last" ? settings.lastPageKey : settings.startPage
    }

    /// Reopens a saved playlist page once the sidebar's playlists are known.
    private func restorePlaylistPage() {
        guard selection == .home, let key = startPageKey, key.hasPrefix("playlist:"),
              let id = key.split(separator: ":", maxSplits: 1).last.map(String.init),
              let playlist = playlists.first(where: { $0.playlistId == id }) else { return }
        selection = .playlist(playlist)
    }

    // MARK: Account

    /// Stops using the sign-in now (Safari itself stays signed in) and deletes any saved one.
    func signOut() {
        signIn.signOut()
        signInChanged()
    }

    /// Starts using Safari's sign-in. Returns whether Safari is signed in to YouTube.
    @discardableResult
    func useSafariSignIn() -> Bool {
        signIn.signIn()
        let ok = signIn.status == .safari
        if ok { signInChanged() }
        return ok
    }

    /// Picks up a new sign-in (or none): new yt-dlp cookies, fresh sidebar and pages.
    private func signInChanged() {
        signInChanges += 1
        settings.refreshResolver()
        playlists = []
        edits.reset()
        Task { await load() }
    }

    /// Loads what the sidebar needs. Safe to call again to refresh.
    /// Dislikes the song (or takes it back); disliking the playing song skips it.
    public func toggleDislike(_ track: Track) {
        let disliking = !edits.isDisliked(track)
        edits.toggleDislike(track)
        if disliking, engine.currentTrack?.videoId == track.videoId, engine.hasNext { engine.next() }
    }

    /// Reloads the sidebar's playlists (and Add to playlist's) until YouTube shows a change,
    /// for up to about 20 seconds.
    func reloadPlaylists(until isCurrent: ([PlaylistSummary]) -> Bool) async {
        for _ in 0..<10 {
            await load()
            if isCurrent(playlists) { return }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    public func load() async {
        guard isSignedIn, let all = try? await ytmusic.libraryPlaylists() else { return }
        // "LM" is Liked Music and "SE" is Episodes for Later; both have their own places.
        playlists = all.filter { !["LM", "SE"].contains($0.playlistId) }
        restorePlaylistPage()
        // Add to playlist's list; YouTube wants a song to ask about, any will do.
        var seed = engine.currentTrack?.videoId
        if seed == nil { seed = (try? await ytmusic.likedSongs(limit: 1))?.tracks.first?.videoId }
        if let seed { await edits.refreshChoices(videoId: seed) }
    }

    #if DEBUG
    /// YTM_PAGE=<playlistId> opens that playlist's page on launch (YTM_PAGE=explore opens Explore,
    /// library:recent|artists|albums|songs a Library page;
    /// YTM_SEARCH=<query> searches).
    static var debugPage: PlaylistSummary? {
        guard let id = ProcessInfo.processInfo.environment["YTM_PAGE"], !id.contains(":") else { return nil }
        let json = #"{"playlistId":"\#(id)","title":"","authors":[],"thumbnails":[]}"#
        return try? JSONDecoder().decode(PlaylistSummary.self, from: Data(json.utf8))
    }

    /// YTM_SNAPSHOT=<dir> writes the window to PNGs a few times (for design review);
    /// YTM_PLAY=liked plays the first liked song (YTM_PLAY="song:<search>", the first song found); YTM_EXPAND=1 opens the now-playing view;
    /// YTM_PANEL=lyrics|queue presses the capsule's Lyrics or Playing next button; YTM_PAUSE=1 pauses once it starts.
    public func debugHooks() async {
        let env = ProcessInfo.processInfo.environment
        var tracks: [Track]?
        if env["YTM_PLAY"] == "liked" {
            tracks = try? await ytmusic.likedSongs(limit: 25).tracks
        } else if let query = env["YTM_PLAY"]?.split(separator: ":", maxSplits: 1), query.first == "song", query.count == 2 {
            // YTM_PLAY="song:<search>" plays the first song found.
            let found = try? await ytmusic.search(String(query[1]), filter: .songs).items
            tracks = found?.compactMap { if case .song(let track) = $0 { track } else { nil } }.prefix(1).map { $0 }
        }
        if let tracks, !tracks.isEmpty, env["YTM_DOWNLOAD"] != nil { // downloads first, then plays
            downloads.download(tracks)
            for _ in 0..<240 {
                if case .done = downloads.state(tracks[0].videoId) { break }
                if case .failed = downloads.state(tracks[0].videoId) { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
            print("download:", downloads.state(tracks[0].videoId), downloads.totalBytes, "bytes"); fflush(stdout)
        }
        if let tracks, !tracks.isEmpty {
            play(tracks, startAt: 0, from: env["YTM_PLAY"] == "liked" ? "Liked music" : "Search")
            if env["YTM_PAUSE"] != nil { // loads the song but pauses as soon as it starts
                for _ in 0..<100 where engine.state != .playing { try? await Task.sleep(for: .milliseconds(50)) }
                engine.pause()
            }
            if env["YTM_KARAOKE"] != nil { // opens karaoke, and says whether the menu item would be on
                for _ in 0..<60 where lyrics.status(for: tracks[0].videoId) == .loading { try? await Task.sleep(for: .milliseconds(250)) }
                print("karaoke: word lyrics", hasWordLyrics, "song:", engine.currentTrack?.title ?? "-", engine.currentTrack?.videoId ?? "-", engine.currentTrack?.album?.name ?? "-", engine.duration ?? 0); fflush(stdout)
                isKaraokeOpen = true
            }
            if let folder = env["YTM_SHARECARD"], let track = engine.currentTrack { // writes every share card style
                await ShareCardView.debugRender(track, model: self, to: folder)
            }
            if let panel = env["YTM_PANEL"] { // lyrics | queue: what the capsule's buttons do
                try? await Task.sleep(for: .seconds(2))
                togglePanel(lyrics: panel == "lyrics")
                if env["YTM_NEXT"] != nil { engine.next() } // puts a song in History
                if let dx = env["YTM_DRAG"].flatMap(Double.init) { // drags the panel's left edge by dx points
                    try? await Task.sleep(for: .seconds(2))
                    if let window = NSApp.windows.first(where: \.isVisible), let view = window.contentView {
                        let width = UserDefaults.standard.object(forKey: "sidePanelWidth") as? Double ?? 330
                        let start = NSPoint(x: view.bounds.width - width + 3, y: view.bounds.midY)
                        func send(_ type: NSEvent.EventType, _ x: Double) {
                            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: start.y), modifierFlags: [],
                                                          timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: window.windowNumber, context: nil,
                                                          eventNumber: 0, clickCount: 1, pressure: 1) { window.sendEvent(e) }
                        }
                        send(.leftMouseDown, start.x)
                        for step in 1...10 { send(.leftMouseDragged, start.x + dx * Double(step) / 10); try? await Task.sleep(for: .milliseconds(16)) }
                        send(.leftMouseUp, start.x + dx)
                        print("panel width:", UserDefaults.standard.double(forKey: "sidePanelWidth"))
                        print("lyrics:", isLyricsOpen, "queue:", isQueueOpen, "nowPlaying:", isNowPlayingOpen,
                              "track:", engine.currentTrack != nil, "state:", engine.state, "signedIn:", isSignedIn,
                              "playlists:", playlists.count)
                        fflush(stdout)
                    }
                }
            }
            if env["YTM_FADE"] != nil { // jumps near the end of the first song and logs the crossfade
                while engine.state != .playing { try? await Task.sleep(for: .milliseconds(200)) }
                if let d = engine.duration { engine.seek(to: d - 9) }
                for _ in 0..<16 {
                    try? await Task.sleep(for: .seconds(1))
                    print(String(format: "t=%.1f song=%@ state=%@ volume=%.2f",
                                 engine.currentTime, engine.currentTrack?.videoId ?? "-", "\(engine.state)", engine.avPlayer.volume))
                    fflush(stdout)
                }
            }
            if env["YTM_EXPAND"] != nil {
                try? await Task.sleep(for: .seconds(2))
                isNowPlayingOpen = true
            }
        }
        if env["YTM_MENUS"] != nil {
            // YTM_MENUS=1 prints the menus as AppKit sees them when opened (titles, shortcuts,
            // enabled, checks), for review.
            try? await Task.sleep(for: .seconds(6))
            for top in NSApp.mainMenu?.items ?? [] {
                guard let menu = top.submenu else { continue }
                menu.delegate?.menuNeedsUpdate?(menu)
                menu.delegate?.menuWillOpen?(menu)
                menu.update()
                print("== \(top.title)")
                defer { menu.delegate?.menuDidClose?(menu) }
                for item in menu.items {
                    if item.isSeparatorItem { print("   ---"); continue }
                    let mods = item.keyEquivalentModifierMask
                    let key = item.keyEquivalent.isEmpty ? "" : (mods.contains(.control) ? "⌃" : "") + (mods.contains(.option) ? "⌥" : "")
                        + (mods.contains(.shift) ? "⇧" : "") + (mods.contains(.command) ? "⌘" : "") + item.keyEquivalent.debugDescription
                    print("   \(item.state == .on ? "✓" : " ") \(item.title)  \(key)\(item.isEnabled ? "" : "  (off)")\(item.submenu.map { " › " + $0.items.map { ($0.state == .on ? "✓" : "") + $0.title }.joined(separator: ", ") } ?? "")")
                }
            }
            fflush(stdout)
        }
        guard let dir = env["YTM_SNAPSHOT"] else { return }
        for i in 1...4 {
            try? await Task.sleep(for: .seconds(4))
            // YTM_SNAPSHOT_WINDOW=<title> picks a window other than the main one.
            let title = env["YTM_SNAPSHOT_WINDOW"]
            guard let view = NSApp.windows.first(where: { $0.isVisible && (title == nil || $0.title == title) })?.contentView?.superview,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("app-\(i).png"))
        }
    }
    #endif

    /// Plays `tracks` from `index`, saying where they came from in the queue panel.
    public func play(_ tracks: [Track], startAt index: Int, from source: String) {
        playbackBehaviour?.chosen = tracks.indices.contains(index) ? tracks[index].videoId : nil
        engine.play(tracks, startAt: index, source: source)
        playingFrom = selection.map { (source, $0) }
    }
}

/// Stands in when yt-dlp isn't installed, so the app still opens and each song says why it can't play.
struct MissingToolResolver: StreamResolver {
    func resolve(videoId: String) async throws -> ResolvedStream {
        throw StreamError.toolMissing("yt-dlp isn't installed. Settings → Storage can install it.")
    }
}

/// The sheet for making a playlist or editing one of yours.
public enum PlaylistSheetMode: Identifiable {
    case new([Track])
    case edit(PlaylistDraft)

    public var id: String {
        switch self {
        case .new: "new"
        case .edit(let draft): "edit-" + draft.playlistId
        }
    }
}

/// One of your playlists' details as they are now, for Edit details….
public struct PlaylistDraft {
    public var playlistId: String
    public var title: String
    public var description: String
    public var privacy: PlaylistPrivacy
}

/// Song → Remove… for the selected songs: its label and what it does.
public struct SelectionRemoval {
    public var label: String
    public var action: () -> Void
}
