//
//  Settings.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI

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
    @ObservationIgnored var onChange: () -> Void = {}

    /// Keys and first values, matching Settings.bundle/Root.plist (iOS only applies the
    /// bundle's own defaults once its page has been opened).
    private static let defaults: [String: Any] = [
        "highQuality": true, "autoplay": true, "crossfade": 0.0, "addsPlaysToHistory": true,
        "appearance": "system", "lyricsSize": "medium",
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
        switch lyricsSize { case "small": .title3; case "large": .largeTitle; default: .title }
    }

    private func read() {
        let d = UserDefaults.standard
        let before = (isHighQuality, autoplay, crossfade)
        set(\.isHighQuality, d.bool(forKey: "highQuality"))
        set(\.autoplay, d.bool(forKey: "autoplay"))
        set(\.crossfade, d.double(forKey: "crossfade").rounded())
        set(\.addsPlaysToHistory, d.bool(forKey: "addsPlaysToHistory"))
        set(\.appearance, d.string(forKey: "appearance") ?? "system")
        set(\.lyricsSize, d.string(forKey: "lyricsSize") ?? "medium")
        if before != (isHighQuality, autoplay, crossfade) { onChange() }
    }

    private func set<V: Equatable>(_ key: ReferenceWritableKeyPath<Settings, V>, _ value: V) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }
}
