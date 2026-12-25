//
//  Settings.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import UIKit

/// The options on Encore's page in the iPhone's Settings app (Settings.bundle). iOS writes
/// them to UserDefaults; this reads them again whenever one changes.
@Observable
final class Settings {
    private(set) var isHighQuality = true
    private(set) var autoplay = true
    private(set) var crossfade = 0.0
    private(set) var addsPlaysToHistory = true
    private(set) var appearance = "system"
    private(set) var lyricsSize = "medium"
    /// A smaller line under each lyric line: Latin letters or a translation.
    private(set) var lyricsExtra = LyricsExtra.none
    private(set) var wordByWord = false
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var last: [AnyHashable]?

    /// Keys and first values, matching Settings.bundle/Root.plist (iOS only applies the
    /// bundle's own defaults once its page has been opened).
    private static let defaults: [String: Any] = [
        "highQuality": true, "autoplay": true, "crossfade": 0.0, "addsPlaysToHistory": true,
        "appearance": "system", "lyricsSize": "medium", "lyricsExtra": "none", BetterLyrics.enabledKey: false,
        DownloadStore.wifiOnlyKey: true, DownloadStore.limitKey: 0,
    ]

    init() {
        UserDefaults.standard.register(defaults: Self.defaults)
        read()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
    }

    var colorScheme: ColorScheme? {
        switch appearance { case "light": .light; case "dark": .dark; default: nil }
    }

    var lyricsFont: Font {
        let size = switch lyricsSize { case "small": 25.0; case "large": 37.0; default: 31.0 }
        return .system(size: UIFontMetrics(forTextStyle: .title1).scaledValue(for: size))
    }

    private func read() {
        let d = UserDefaults.standard
        set(\.isHighQuality, d.bool(forKey: "highQuality"))
        set(\.autoplay, d.bool(forKey: "autoplay"))
        set(\.crossfade, d.double(forKey: "crossfade").rounded())
        set(\.addsPlaysToHistory, d.bool(forKey: "addsPlaysToHistory"))
        set(\.appearance, d.string(forKey: "appearance") ?? "system")
        set(\.lyricsSize, d.string(forKey: "lyricsSize") ?? "medium")
        set(\.lyricsExtra, d.string(forKey: "lyricsExtra").flatMap(LyricsExtra.init) ?? .none)
        set(\.wordByWord, d.bool(forKey: BetterLyrics.enabledKey))
        if let last, last != playback { onChange() }
        last = playback
    }

    /// What the player, lyrics and downloads need to hear about.
    private var playback: [AnyHashable] {
        [isHighQuality, autoplay, crossfade, wordByWord, UserDefaults.standard.bool(forKey: DownloadStore.wifiOnlyKey),
         UserDefaults.standard.integer(forKey: DownloadStore.limitKey)]
    }

    /// Changed from the lyrics themselves as well as the Settings app.
    func setLyrics(extra: LyricsExtra) { UserDefaults.standard.set(extra.rawValue, forKey: "lyricsExtra") }
    func setLyrics(wordByWord: Bool) { UserDefaults.standard.set(wordByWord, forKey: BetterLyrics.enabledKey) }

    private func set<V: Equatable>(_ key: ReferenceWritableKeyPath<Settings, V>, _ value: V) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }
}
