//
//  AppSettings.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import Foundation
import PlayerKit
import YTMusicKit

/// The Settings window's choices (DESIGN.md → Settings), kept in UserDefaults on this Mac.
/// Playback choices are passed on to the player as they change.
@MainActor @Observable
public final class AppSettings {
    private let defaults = UserDefaults.standard
    @ObservationIgnored private let engine: PlayerEngine
    /// Builds the stream resolver for the chosen quality (high: 256 kbps, normal: 128 kbps).
    @ObservationIgnored private let makeResolver: (_ high: Bool) -> any StreamResolver

    // MARK: General

    /// The page Encore opens on: "home", "last" (the last page shown), a page's key
    /// ("explore", "liked", …) or "playlist:<id>".
    public var startPage: String { didSet { defaults.set(startPage, forKey: Key.startPage) } }
    /// When off, songs and albums marked E are left out of lists, search and cards.
    public var showsExplicit: Bool { didSet { defaults.set(showsExplicit, forKey: Key.showsExplicit) } }
    /// When off, searches aren't remembered.
    public var keepsRecentSearches: Bool { didSet { defaults.set(keepsRecentSearches, forKey: Key.keepsRecentSearches) } }
    /// Report songs played in Encore to YouTube (your history and recommendations).
    public var addsPlaysToHistory: Bool { didSet { defaults.set(addsPlaysToHistory, forKey: Key.addsPlaysToHistory) } }

    /// When on, closing the main window quits Encore; when off (the standard), the music
    /// keeps playing and clicking Encore in the Dock brings the window back.
    public var quitsOnClose: Bool { didSet { defaults.set(quitsOnClose, forKey: Key.quitsOnClose) } }
    /// Left out of search, Home, Explore and artist pages (and lists) when on.
    public var hidesVideos: Bool { didSet { defaults.set(hidesVideos, forKey: Key.hidesVideos) } }
    public var hidesPodcasts: Bool { didSet { defaults.set(hidesPodcasts, forKey: Key.hidesPodcasts) } }
    public var asksBeforeRemovingSongs: Bool { didSet { defaults.set(asksBeforeRemovingSongs, forKey: Key.asksBeforeRemovingSongs) } }
    public var asksBeforeRemovingFromLibrary: Bool {
        didSet { defaults.set(asksBeforeRemovingFromLibrary, forKey: Key.asksBeforeRemovingFromLibrary) }
    }
    /// A notification when the song changes (off until turned on; macOS asks once).
    public var notifiesOnSongChange: Bool { didSet { defaults.set(notifiesOnSongChange, forKey: Key.notifiesOnSongChange) } }
    /// Only while Encore isn't the app in front.
    public var notifiesOnlyInBackground: Bool {
        didSet { defaults.set(notifiesOnlyInBackground, forKey: Key.notifiesOnlyInBackground) }
    }

    // MARK: Mini player

    public var miniPlayerStyle: MiniPlayerStyle { didSet { save(miniPlayerStyle.rawValue, Key.miniPlayerStyle) } }
    public var miniPlayerButtons: Set<MiniPlayerButton> {
        didSet { defaults.set(miniPlayerButtons.map(\.rawValue).sorted(), forKey: Key.miniPlayerButtons) }
    }
    public var miniPlayerLyrics: MiniPlayerLyrics { didSet { save(miniPlayerLyrics.rawValue, Key.miniPlayerLyrics) } }
    public var miniPlayerOnTop: Bool { didSet { defaults.set(miniPlayerOnTop, forKey: Key.miniPlayerOnTop) } }

    // MARK: Layout

    /// Which optional columns song lists show (Plays only where YouTube gives play counts).
    public var songColumns: Set<SongColumn> {
        didSet { defaults.set(songColumns.map(\.rawValue).sorted(), forKey: Key.songColumns) }
    }
    public var headerSize: HeaderSize { didSet { defaults.set(headerSize.rawValue, forKey: Key.headerSize) } }

    // MARK: Player bar

    public var playerBarPosition: PlayerBarPosition { didSet { save(playerBarPosition.rawValue, Key.playerBarPosition) } }
    public var playerBarSize: PlayerBarSize { didSet { save(playerBarSize.rawValue, Key.playerBarSize) } }
    public var progressStyle: ProgressStyle { didSet { save(progressStyle.rawValue, Key.progressStyle) } }
    public var artworkClick: PlayerBarClick { didSet { save(artworkClick.rawValue, Key.artworkClick) } }
    public var titleClick: PlayerBarClick { didSet { save(titleClick.rawValue, Key.titleClick) } }

    // MARK: Lyrics look

    /// 0–4: smaller to larger than the standard size (2).
    public var lyricsTextSize: Int { didSet { defaults.set(lyricsTextSize, forKey: Key.lyricsTextSize) } }
    public var lyricsAlignment: LyricsAlignment { didSet { save(lyricsAlignment.rawValue, Key.lyricsAlignment) } }
    public var lyricsHighlight: LyricsHighlight { didSet { save(lyricsHighlight.rawValue, Key.lyricsHighlight) } }
    public var lyricsExtra: LyricsExtra { didSet { save(lyricsExtra.rawValue, Key.lyricsExtra) } }
    /// 0–3: how much the lines not being sung are blurred (2 is the standard).
    public var lyricsBlur: Int { didSet { defaults.set(lyricsBlur, forKey: Key.lyricsBlur) } }

    private func save(_ value: String, _ key: String) { defaults.set(value, forKey: key) }

    /// Lyric text size for a place's standard size (26 in Now playing, 22 in the side panel).
    func lyricsSize(standard: CGFloat) -> CGFloat {
        (standard * [0.78, 0.89, 1, 1.15, 1.32][min(max(lyricsTextSize, 0), 4)]).rounded()
    }

    var lyricsBlurRadius: CGFloat { [0, 1.2, 2.5, 4.5][min(max(lyricsBlur, 0), 3)] }

    // MARK: Playback

    /// 256 kbps (itag 141) when on, 128 kbps (itag 140) when off; applies from the next song.
    public var highQuality: Bool {
        didSet {
            defaults.set(highQuality, forKey: Key.highQuality)
            applyQuality()
        }
    }
    public var autoplay: Bool {
        get { engine.autoplay }
        set { engine.autoplay = newValue; defaults.set(newValue, forKey: Key.autoplay) }
    }
    public var prefersSongs: Bool {
        didSet {
            defaults.set(prefersSongs, forKey: Key.prefersSongs)
            engine.prefersSongs = prefersSongs
        }
    }
    public var doubleClick: DoubleClickAction { didSet { save(doubleClick.rawValue, Key.doubleClick) } }
    /// Passes over songs you've disliked, wherever they come up in the queue.
    public var skipsDisliked: Bool { didSet { defaults.set(skipsDisliked, forKey: Key.skipsDisliked) } }
    /// Brings back the last song, its position and the queue at launch, paused.
    public var resumesAtLaunch: Bool { didSet { defaults.set(resumesAtLaunch, forKey: Key.resumesAtLaunch) } }
    /// How much ⌘↑ and ⌘↓ change the volume (0.05, 0.1 or 0.2).
    public var volumeStep: Double { didSet { defaults.set(volumeStep, forKey: Key.volumeStep) } }

    // MARK: Lyrics

    /// Word-by-word lyrics from Better Lyrics (off by default: it sends the song's details
    /// to Better Lyrics). LyricsStore reads it when it loads a song.
    public var wordByWordLyrics: Bool { didSet { defaults.set(wordByWordLyrics, forKey: Key.wordByWordLyrics) } }

    // MARK: Sound

    public var equalizer: Equalizer {
        didSet {
            engine.equalizer = equalizer
            defaults.set(try? JSONEncoder().encode(equalizer), forKey: Key.equalizer)
        }
    }
    /// Presets you saved (Settings → Sound → Save as preset…).
    var eqCustomPresets: [EQPreset] {
        didSet { defaults.set(try? JSONEncoder().encode(eqCustomPresets), forKey: Key.eqPresets) }
    }
    /// The preset matching the current bands, or "Custom".
    var eqPresetName: String {
        (EQPreset.builtIn + eqCustomPresets).first { $0.gains == equalizer.gains }?.name ?? "Custom"
    }
    func applyPreset(named name: String) {
        if let p = (EQPreset.builtIn + eqCustomPresets).first(where: { $0.name == name }) { equalizer.gains = p.gains }
    }
    func savePreset(named raw: String) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !EQPreset.builtIn.contains(where: { $0.name == name }) else { return }
        eqCustomPresets.removeAll { $0.name == name }
        eqCustomPresets.append(EQPreset(name: name, gains: equalizer.gains))
    }
    func deletePreset(named name: String) { eqCustomPresets.removeAll { $0.name == name } }

    public var playbackSpeed: Double { didSet { defaults.set(playbackSpeed, forKey: Key.playbackSpeed); applySpeed() } }
    public var speedOnlyForPodcasts: Bool { didSet { defaults.set(speedOnlyForPodcasts, forKey: Key.speedOnlyForPodcasts); applySpeed() } }
    public var keepsPitch: Bool {
        didSet { defaults.set(keepsPitch, forKey: Key.keepsPitch); engine.keepsPitch = keepsPitch }
    }
    public var sleepFadesOut: Bool { didSet { defaults.set(sleepFadesOut, forKey: Key.sleepFadesOut) } }

    /// Sets the speed for the song now playing (podcasts only, unless that's off).
    func applySpeed() {
        let podcast = engine.currentTrack?.isPodcastEpisode ?? false
        engine.playbackRate = speedOnlyForPodcasts && !podcast ? 1 : Float(playbackSpeed)
    }

    // MARK: Crossfade

    public var crossfades: Bool { didSet { saveCrossfade() } }
    /// 1–12 seconds.
    public var crossfadeSeconds: Double { didSet { saveCrossfade() } }
    public var keepsAlbumsGapless: Bool { didSet { saveCrossfade() } }
    public var crossfadesOnSkip: Bool { didSet { saveCrossfade() } }

    private func saveCrossfade() {
        defaults.set(crossfades, forKey: Key.crossfades)
        defaults.set(crossfadeSeconds, forKey: Key.crossfadeSeconds)
        defaults.set(keepsAlbumsGapless, forKey: Key.keepsAlbumsGapless)
        defaults.set(crossfadesOnSkip, forKey: Key.crossfadesOnSkip)
        applyCrossfade()
    }

    private func applyCrossfade() {
        engine.crossfade = Crossfade(isOn: crossfades, seconds: crossfadeSeconds,
                                     keepsAlbumsGapless: keepsAlbumsGapless, onSkip: crossfadesOnSkip)
    }

    enum Key {
        static let startsOnLastPage = "startsOnLastPage", lastPage = "lastPage", startPage = "startPage"
        static let songColumns = "songColumns", headerSize = "headerSize"
        static let playerBarPosition = "playerBarPosition", playerBarSize = "playerBarSize"
        static let progressStyle = "progressStyle", artworkClick = "artworkClick", titleClick = "titleClick"
        static let lyricsTextSize = "lyricsTextSize", lyricsAlignment = "lyricsAlignment"
        static let lyricsHighlight = "lyricsHighlight", lyricsExtra = "lyricsExtra", lyricsBlur = "lyricsBlur"
        static let showsExplicit = "showsExplicit", keepsRecentSearches = "keepsRecentSearches"
        static let addsPlaysToHistory = "addsPlaysToHistory"
        static let highQuality = "highQuality", autoplay = "autoplay", prefersSongs = "prefersSongs"
        static let volumeStep = "volumeStep"
        static let quitsOnClose = "quitsOnClose", hidesVideos = "hidesVideos", hidesPodcasts = "hidesPodcasts"
        static let asksBeforeRemovingSongs = "asksBeforeRemovingSongs"
        static let asksBeforeRemovingFromLibrary = "asksBeforeRemovingFromLibrary"
        static let notifiesOnSongChange = "notifiesOnSongChange", notifiesOnlyInBackground = "notifiesOnlyInBackground"
        static let miniPlayerStyle = "miniPlayerStyle", miniPlayerButtons = "miniPlayerButtons"
        static let miniPlayerLyrics = "miniPlayerLyrics", miniPlayerOnTop = "miniPlayerOnTop"
        static let doubleClick = "doubleClick", skipsDisliked = "skipsDisliked", resumesAtLaunch = "resumesAtLaunch"
        static let crossfades = "crossfades", crossfadeSeconds = "crossfadeSeconds"
        static let keepsAlbumsGapless = "keepsAlbumsGapless", crossfadesOnSkip = "crossfadesOnSkip"
        static let wordByWordLyrics = BetterLyrics.enabledKey
        static let equalizer = "equalizer", eqPresets = "eqPresets", playbackSpeed = "playbackSpeed"
        static let speedOnlyForPodcasts = "speedOnlyForPodcasts", keepsPitch = "keepsPitch", sleepFadesOut = "sleepFadesOut"
    }

    init(engine: PlayerEngine, makeResolver: @escaping (_ high: Bool) -> any StreamResolver) {
        self.engine = engine
        self.makeResolver = makeResolver
        defaults.register(defaults: [
            Key.startsOnLastPage: false, Key.showsExplicit: true, Key.keepsRecentSearches: true, Key.addsPlaysToHistory: true,
            Key.highQuality: true, Key.autoplay: true, Key.prefersSongs: false, Key.volumeStep: 0.1,
            Key.crossfades: false, Key.crossfadeSeconds: 6.0, Key.keepsAlbumsGapless: true, Key.crossfadesOnSkip: false,
            Key.wordByWordLyrics: false,
            Key.quitsOnClose: false, Key.hidesVideos: false, Key.hidesPodcasts: false,
            Key.asksBeforeRemovingSongs: true, Key.asksBeforeRemovingFromLibrary: true,
            Key.notifiesOnSongChange: false, Key.notifiesOnlyInBackground: true, Key.miniPlayerOnTop: true,
            Key.skipsDisliked: true, Key.resumesAtLaunch: true,
            Key.playbackSpeed: 1.0, Key.speedOnlyForPodcasts: true, Key.keepsPitch: true, Key.sleepFadesOut: true,
        ])
        // Before 0.0.6 this was a Home / Last page switch.
        startPage = defaults.string(forKey: Key.startPage) ?? (defaults.bool(forKey: Key.startsOnLastPage) ? "last" : "home")
        songColumns = Set((defaults.stringArray(forKey: Key.songColumns) ?? SongColumn.allCases.map(\.rawValue))
            .compactMap(SongColumn.init(rawValue:)))
        headerSize = defaults.string(forKey: Key.headerSize).flatMap(HeaderSize.init(rawValue:)) ?? .large
        func load<T: RawRepresentable<String>>(_ key: String, _ fallback: T) -> T {
            UserDefaults.standard.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
        }
        playerBarPosition = load(Key.playerBarPosition, PlayerBarPosition.floating)
        playerBarSize = load(Key.playerBarSize, PlayerBarSize.regular)
        progressStyle = load(Key.progressStyle, ProgressStyle.line)
        artworkClick = load(Key.artworkClick, PlayerBarClick.nowPlaying)
        titleClick = load(Key.titleClick, PlayerBarClick.album)
        lyricsTextSize = defaults.object(forKey: Key.lyricsTextSize) as? Int ?? 2
        lyricsAlignment = load(Key.lyricsAlignment, LyricsAlignment.left)
        lyricsHighlight = load(Key.lyricsHighlight, LyricsHighlight.white)
        lyricsExtra = load(Key.lyricsExtra, LyricsExtra.none)
        lyricsBlur = defaults.object(forKey: Key.lyricsBlur) as? Int ?? 2
        showsExplicit = defaults.bool(forKey: Key.showsExplicit)
        quitsOnClose = defaults.bool(forKey: Key.quitsOnClose)
        hidesVideos = defaults.bool(forKey: Key.hidesVideos)
        hidesPodcasts = defaults.bool(forKey: Key.hidesPodcasts)
        asksBeforeRemovingSongs = defaults.bool(forKey: Key.asksBeforeRemovingSongs)
        asksBeforeRemovingFromLibrary = defaults.bool(forKey: Key.asksBeforeRemovingFromLibrary)
        notifiesOnSongChange = defaults.bool(forKey: Key.notifiesOnSongChange)
        notifiesOnlyInBackground = defaults.bool(forKey: Key.notifiesOnlyInBackground)
        miniPlayerStyle = load(Key.miniPlayerStyle, MiniPlayerStyle.compact)
        miniPlayerButtons = defaults.stringArray(forKey: Key.miniPlayerButtons)
            .map { Set($0.compactMap(MiniPlayerButton.init(rawValue:))) } ?? MiniPlayerButton.standard
        miniPlayerLyrics = load(Key.miniPlayerLyrics, MiniPlayerLyrics.line)
        miniPlayerOnTop = defaults.bool(forKey: Key.miniPlayerOnTop)
        doubleClick = load(Key.doubleClick, DoubleClickAction.list)
        skipsDisliked = defaults.bool(forKey: Key.skipsDisliked)
        resumesAtLaunch = defaults.bool(forKey: Key.resumesAtLaunch)
        keepsRecentSearches = defaults.bool(forKey: Key.keepsRecentSearches)
        addsPlaysToHistory = defaults.bool(forKey: Key.addsPlaysToHistory)
        highQuality = defaults.bool(forKey: Key.highQuality)
        prefersSongs = defaults.bool(forKey: Key.prefersSongs)
        volumeStep = defaults.double(forKey: Key.volumeStep)
        crossfades = defaults.bool(forKey: Key.crossfades)
        crossfadeSeconds = defaults.double(forKey: Key.crossfadeSeconds)
        keepsAlbumsGapless = defaults.bool(forKey: Key.keepsAlbumsGapless)
        crossfadesOnSkip = defaults.bool(forKey: Key.crossfadesOnSkip)
        wordByWordLyrics = defaults.bool(forKey: Key.wordByWordLyrics)
        equalizer = defaults.data(forKey: Key.equalizer).flatMap { try? JSONDecoder().decode(Equalizer.self, from: $0) } ?? Equalizer()
        eqCustomPresets = defaults.data(forKey: Key.eqPresets).flatMap { try? JSONDecoder().decode([EQPreset].self, from: $0) } ?? []
        playbackSpeed = defaults.double(forKey: Key.playbackSpeed)
        speedOnlyForPodcasts = defaults.bool(forKey: Key.speedOnlyForPodcasts)
        keepsPitch = defaults.bool(forKey: Key.keepsPitch)
        sleepFadesOut = defaults.bool(forKey: Key.sleepFadesOut)
        engine.equalizer = equalizer
        engine.keepsPitch = keepsPitch
        applySpeed()
        applyCrossfade()
        engine.autoplay = defaults.bool(forKey: Key.autoplay)
        engine.prefersSongs = prefersSongs
        if !highQuality { applyQuality() }
    }

    /// Reads every setting again from UserDefaults, after a profile switch or an import
    /// changed them there. Same reads as `init`.
    func reload() {
        let oldQuality = highQuality
        // Before 0.0.6 this was a Home / Last page switch.
        startPage = defaults.string(forKey: Key.startPage) ?? (defaults.bool(forKey: Key.startsOnLastPage) ? "last" : "home")
        songColumns = Set((defaults.stringArray(forKey: Key.songColumns) ?? SongColumn.allCases.map(\.rawValue))
            .compactMap(SongColumn.init(rawValue:)))
        headerSize = defaults.string(forKey: Key.headerSize).flatMap(HeaderSize.init(rawValue:)) ?? .large
        func load<T: RawRepresentable<String>>(_ key: String, _ fallback: T) -> T {
            UserDefaults.standard.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
        }
        playerBarPosition = load(Key.playerBarPosition, PlayerBarPosition.floating)
        playerBarSize = load(Key.playerBarSize, PlayerBarSize.regular)
        progressStyle = load(Key.progressStyle, ProgressStyle.line)
        artworkClick = load(Key.artworkClick, PlayerBarClick.nowPlaying)
        titleClick = load(Key.titleClick, PlayerBarClick.album)
        lyricsTextSize = defaults.object(forKey: Key.lyricsTextSize) as? Int ?? 2
        lyricsAlignment = load(Key.lyricsAlignment, LyricsAlignment.left)
        lyricsHighlight = load(Key.lyricsHighlight, LyricsHighlight.white)
        lyricsExtra = load(Key.lyricsExtra, LyricsExtra.none)
        lyricsBlur = defaults.object(forKey: Key.lyricsBlur) as? Int ?? 2
        showsExplicit = defaults.bool(forKey: Key.showsExplicit)
        quitsOnClose = defaults.bool(forKey: Key.quitsOnClose)
        hidesVideos = defaults.bool(forKey: Key.hidesVideos)
        hidesPodcasts = defaults.bool(forKey: Key.hidesPodcasts)
        asksBeforeRemovingSongs = defaults.bool(forKey: Key.asksBeforeRemovingSongs)
        asksBeforeRemovingFromLibrary = defaults.bool(forKey: Key.asksBeforeRemovingFromLibrary)
        notifiesOnSongChange = defaults.bool(forKey: Key.notifiesOnSongChange)
        notifiesOnlyInBackground = defaults.bool(forKey: Key.notifiesOnlyInBackground)
        miniPlayerStyle = load(Key.miniPlayerStyle, MiniPlayerStyle.compact)
        miniPlayerButtons = defaults.stringArray(forKey: Key.miniPlayerButtons)
            .map { Set($0.compactMap(MiniPlayerButton.init(rawValue:))) } ?? MiniPlayerButton.standard
        miniPlayerLyrics = load(Key.miniPlayerLyrics, MiniPlayerLyrics.line)
        miniPlayerOnTop = defaults.bool(forKey: Key.miniPlayerOnTop)
        doubleClick = load(Key.doubleClick, DoubleClickAction.list)
        skipsDisliked = defaults.bool(forKey: Key.skipsDisliked)
        resumesAtLaunch = defaults.bool(forKey: Key.resumesAtLaunch)
        keepsRecentSearches = defaults.bool(forKey: Key.keepsRecentSearches)
        addsPlaysToHistory = defaults.bool(forKey: Key.addsPlaysToHistory)
        highQuality = defaults.bool(forKey: Key.highQuality)
        prefersSongs = defaults.bool(forKey: Key.prefersSongs)
        volumeStep = defaults.double(forKey: Key.volumeStep)
        crossfades = defaults.bool(forKey: Key.crossfades)
        crossfadeSeconds = defaults.double(forKey: Key.crossfadeSeconds)
        keepsAlbumsGapless = defaults.bool(forKey: Key.keepsAlbumsGapless)
        crossfadesOnSkip = defaults.bool(forKey: Key.crossfadesOnSkip)
        wordByWordLyrics = defaults.bool(forKey: Key.wordByWordLyrics)
        equalizer = defaults.data(forKey: Key.equalizer).flatMap { try? JSONDecoder().decode(Equalizer.self, from: $0) } ?? Equalizer()
        eqCustomPresets = defaults.data(forKey: Key.eqPresets).flatMap { try? JSONDecoder().decode([EQPreset].self, from: $0) } ?? []
        playbackSpeed = defaults.double(forKey: Key.playbackSpeed)
        speedOnlyForPodcasts = defaults.bool(forKey: Key.speedOnlyForPodcasts)
        keepsPitch = defaults.bool(forKey: Key.keepsPitch)
        sleepFadesOut = defaults.bool(forKey: Key.sleepFadesOut)
        engine.equalizer = equalizer
        engine.keepsPitch = keepsPitch
        applySpeed()
        applyCrossfade()
        engine.autoplay = defaults.bool(forKey: Key.autoplay)
        engine.prefersSongs = prefersSongs
        if highQuality != oldQuality { applyQuality() }
    }

    /// Rebuilds the stream resolver, after the quality or the sign-in changed.
    func refreshResolver() { applyQuality() }

    private func applyQuality() {
        let resolver = makeResolver(highQuality)
        let streams = engine.streams
        Task { await streams.setResolver(resolver) }
    }

    /// The page to open on launch, saved as a short key ("home", "playlist:<id>").
    var lastPageKey: String? {
        get { defaults.string(forKey: Key.lastPage) }
        set { defaults.set(newValue, forKey: Key.lastPage) }
    }

    /// `tracks` without explicit songs, music videos or podcast episodes, when those are hidden.
    func visible(_ tracks: [Track]) -> [Track] {
        guard !showsExplicit || hidesVideos || hidesPodcasts else { return tracks }
        return tracks.filter { shows($0) }
    }

    func shows(_ track: Track) -> Bool {
        (showsExplicit || !track.isExplicit) && !(hidesVideos && track.isMusicVideo)
            && !(hidesPodcasts && track.isPodcastEpisode)
    }

    /// Whether a search result or shelf card is shown (videos and podcasts can be hidden).
    func shows(_ item: SearchResult) -> Bool {
        switch item {
        case .song(let t): shows(t)
        case .video(let t): !hidesVideos && shows(t)
        case .episode(let t): !hidesPodcasts && shows(t)
        case .other(let kind, _, _): !(hidesPodcasts && kind.localizedCaseInsensitiveContains("podcast"))
        default: true
        }
    }
}
