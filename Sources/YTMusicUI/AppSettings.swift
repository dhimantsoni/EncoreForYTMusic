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

    // MARK: Layout

    /// Which optional columns song lists show (Plays only where YouTube gives play counts).
    public var songColumns: Set<SongColumn> {
        didSet { defaults.set(songColumns.map(\.rawValue).sorted(), forKey: Key.songColumns) }
    }
    public var headerSize: HeaderSize { didSet { defaults.set(headerSize.rawValue, forKey: Key.headerSize) } }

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
    /// How much ⌘↑ and ⌘↓ change the volume (0.05, 0.1 or 0.2).
    public var volumeStep: Double { didSet { defaults.set(volumeStep, forKey: Key.volumeStep) } }

    // MARK: Lyrics

    /// Word-by-word lyrics from Better Lyrics (off by default: it sends the song's details
    /// to Better Lyrics). LyricsStore reads it when it loads a song.
    public var wordByWordLyrics: Bool { didSet { defaults.set(wordByWordLyrics, forKey: Key.wordByWordLyrics) } }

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
        static let showsExplicit = "showsExplicit", keepsRecentSearches = "keepsRecentSearches"
        static let addsPlaysToHistory = "addsPlaysToHistory"
        static let highQuality = "highQuality", autoplay = "autoplay", prefersSongs = "prefersSongs"
        static let volumeStep = "volumeStep"
        static let crossfades = "crossfades", crossfadeSeconds = "crossfadeSeconds"
        static let keepsAlbumsGapless = "keepsAlbumsGapless", crossfadesOnSkip = "crossfadesOnSkip"
        static let wordByWordLyrics = BetterLyrics.enabledKey
    }

    init(engine: PlayerEngine, makeResolver: @escaping (_ high: Bool) -> any StreamResolver) {
        self.engine = engine
        self.makeResolver = makeResolver
        defaults.register(defaults: [
            Key.startsOnLastPage: false, Key.showsExplicit: true, Key.keepsRecentSearches: true, Key.addsPlaysToHistory: true,
            Key.highQuality: true, Key.autoplay: true, Key.prefersSongs: false, Key.volumeStep: 0.1,
            Key.crossfades: false, Key.crossfadeSeconds: 6.0, Key.keepsAlbumsGapless: true, Key.crossfadesOnSkip: false,
            Key.wordByWordLyrics: false,
        ])
        // Before 0.0.6 this was a Home / Last page switch.
        startPage = defaults.string(forKey: Key.startPage) ?? (defaults.bool(forKey: Key.startsOnLastPage) ? "last" : "home")
        songColumns = Set((defaults.stringArray(forKey: Key.songColumns) ?? SongColumn.allCases.map(\.rawValue))
            .compactMap(SongColumn.init(rawValue:)))
        headerSize = defaults.string(forKey: Key.headerSize).flatMap(HeaderSize.init(rawValue:)) ?? .large
        showsExplicit = defaults.bool(forKey: Key.showsExplicit)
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
        applyCrossfade()
        engine.autoplay = defaults.bool(forKey: Key.autoplay)
        engine.prefersSongs = prefersSongs
        if !highQuality { applyQuality() }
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

    /// `tracks` without explicit songs when those are hidden.
    func visible(_ tracks: [Track]) -> [Track] {
        showsExplicit ? tracks : tracks.filter { !$0.isExplicit }
    }
}
