//
//  Profiles.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import AppKit
import Foundation
import PlayerKit
import UniformTypeIdentifiers

/// The parts of Encore's settings a profile can set.
public enum ProfilePart: String, Codable, CaseIterable, Sendable {
    case appearance, layout, sound, behaviour

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .layout: "Layout"
        case .sound: "Sound"
        case .behaviour: "Behaviour"
        }
    }

    var detail: String {
        switch self {
        case .appearance: "Theme, accent, background, font, lyrics look"
        case .layout: "Player bar, mini player, song columns, page headers"
        case .sound: "Equalizer, playback speed, crossfade"
        case .behaviour: "Notifications, double-click, hiding, asking before removing"
        }
    }

    /// The UserDefaults keys that belong to this part.
    var keys: [String] {
        typealias K = AppSettings.Key
        switch self {
        case .appearance:
            return [ThemeStore.themeKey, ThemeStore.nameKey, K.lyricsTextSize, K.lyricsAlignment,
                    K.lyricsHighlight, K.lyricsExtra, K.lyricsBlur]
        case .layout:
            return [K.playerBarPosition, K.playerBarSize, K.progressStyle, K.artworkClick, K.titleClick,
                    K.songColumns, K.headerSize, K.miniPlayerStyle, K.miniPlayerButtons, K.miniPlayerLyrics, K.miniPlayerOnTop]
        case .sound:
            return [K.equalizer, K.playbackSpeed, K.speedOnlyForPodcasts, K.keepsPitch,
                    K.crossfades, K.crossfadeSeconds, K.keepsAlbumsGapless, K.crossfadesOnSkip]
        case .behaviour:
            return [K.notifiesOnSongChange, K.notifiesOnlyInBackground, K.quitsOnClose, K.hidesVideos, K.hidesPodcasts,
                    K.asksBeforeRemovingSongs, K.asksBeforeRemovingFromLibrary, K.doubleClick, K.skipsDisliked, K.showsExplicit]
        }
    }
}

/// A named set of settings: the values of the parts it sets, saved as they were last used.
public struct Profile: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var parts: Set<ProfilePart>
    /// Property-list values by UserDefaults key; a missing key means Encore's standard value.
    var values: [String: Data]

    var isDefault: Bool { name == "Default" && parts == Set(ProfilePart.allCases) }
}

/// Your profiles and the one in use (Settings → Profiles). Switching saves what you changed
/// into the profile you're leaving, then applies the new one's parts; parts it doesn't set
/// stay as they are.
@MainActor @Observable
public final class ProfileStore {
    public private(set) var profiles: [Profile] = []
    public private(set) var currentID: UUID?
    /// The profile in use before a Focus switched it, to go back to when that Focus ends.
    @ObservationIgnored private var beforeFocus: UUID?

    /// Set by the app: re-reads the settings and the theme after a switch.
    @ObservationIgnored var reloadAll: @MainActor () -> Void = {}
    private static let key = "profiles", currentKey = "currentProfile", beforeFocusKey = "profileBeforeFocus"
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Profile].self, from: data) {
            profiles = saved
        } else {
            profiles = Self.builtIns(from: Self.snapshot(ProfilePart.allCases))
        }
        currentID = defaults.string(forKey: Self.currentKey).flatMap(UUID.init) ?? profiles.first?.id
        beforeFocus = defaults.string(forKey: Self.beforeFocusKey).flatMap(UUID.init)
    }

    public var current: Profile? { profiles.first { $0.id == currentID } }

    // MARK: Switching

    public func switchTo(_ id: UUID) {
        guard id != currentID, let next = profiles.first(where: { $0.id == id }) else { return }
        saveCurrent()
        for part in next.parts {
            for key in part.keys {
                if let data = next.values[key], let value = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        currentID = id
        defaults.set(id.uuidString, forKey: Self.currentKey)
        reloadAll()
    }

    public func switchTo(named name: String) {
        if let p = profiles.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) { switchTo(p.id) }
    }

    /// A Focus turned on (with this profile) or off (nil: back to the one before).
    public func focusChanged(to id: UUID?) {
        if let id {
            if beforeFocus == nil, let currentID, currentID != id {
                beforeFocus = currentID
                defaults.set(currentID.uuidString, forKey: Self.beforeFocusKey)
            }
            switchTo(id)
        } else if let back = beforeFocus {
            beforeFocus = nil
            defaults.removeObject(forKey: Self.beforeFocusKey)
            switchTo(back)
        }
    }

    /// Keeps the current settings in the profile in use (for its parts).
    func saveCurrent() {
        guard let i = profiles.firstIndex(where: { $0.id == currentID }) else { return }
        profiles[i].values.merge(Self.snapshot(Array(profiles[i].parts))) { $1 }
        for part in profiles[i].parts { for key in part.keys where defaults.object(forKey: key) == nil { profiles[i].values[key] = nil } }
        persist()
    }

    // MARK: Editing

    /// A new profile with today's settings, all parts on.
    @discardableResult
    public func add(named name: String) -> UUID {
        let p = Profile(id: UUID(), name: uniqueName(name), parts: Set(ProfilePart.allCases),
                        values: Self.snapshot(ProfilePart.allCases))
        profiles.append(p)
        persist()
        return p.id
    }

    public func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[i].name = uniqueName(name, except: id)
        persist()
    }

    public func setPart(_ part: ProfilePart, on: Bool, for id: UUID) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        if on {
            profiles[i].parts.insert(part)
            // Starts from today's values for that part.
            if id == currentID { profiles[i].values.merge(Self.snapshot([part])) { $1 } }
        } else {
            profiles[i].parts.remove(part)
        }
        persist()
    }

    public func delete(_ id: UUID) {
        guard profiles.count > 1 else { return }
        if id == currentID, let other = profiles.first(where: { $0.id != id }) {
            // Its settings stay in place; the other profile just becomes current.
            currentID = other.id
            defaults.set(other.id.uuidString, forKey: Self.currentKey)
        }
        profiles.removeAll { $0.id == id }
        persist()
    }

    private func uniqueName(_ base: String, except id: UUID? = nil) -> String {
        var name = base, n = 2
        while profiles.contains(where: { $0.name == name && $0.id != id }) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(profiles), forKey: Self.key)
    }

    /// Re-reads everything, after an import.
    func reload() {
        if let data = defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Profile].self, from: data) { profiles = saved }
        currentID = defaults.string(forKey: Self.currentKey).flatMap(UUID.init) ?? profiles.first?.id
    }

    // MARK: Values

    static func snapshot(_ parts: [ProfilePart]) -> [String: Data] {
        var out: [String: Data] = [:]
        for key in parts.flatMap(\.keys) {
            if let v = UserDefaults.standard.object(forKey: key),
               let data = try? PropertyListSerialization.data(fromPropertyList: v, format: .binary, options: 0) {
                out[key] = data
            }
        }
        return out
    }

    private static func encode(_ value: Any) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
    }

    /// Default (today's settings) plus Work, Focus and Party, each from today's settings with a few changes.
    static func builtIns(from now: [String: Data]) -> [Profile] {
        typealias K = AppSettings.Key
        func theme(_ name: String) -> [String: Data] {
            guard let t = Theme.presets.first(where: { $0.name == name })?.theme,
                  let json = try? JSONEncoder().encode(t), let a = encode(json), let b = encode(name) else { return [:] }
            return [ThemeStore.themeKey: a, ThemeStore.nameKey: b]
        }
        func eq(_ preset: String, on: Bool) -> [String: Data] {
            let gains = EQPreset.builtIn.first { $0.name == preset }?.gains ?? Array(repeating: 0, count: 10)
            guard let json = try? JSONEncoder().encode(Equalizer(isOn: on, gains: gains)), let d = encode(json) else { return [:] }
            return [K.equalizer: d]
        }
        func set(_ pairs: [String: Any]) -> [String: Data] { pairs.compactMapValues(encode) }
        var party = theme("Encore")
        if let t = try? JSONEncoder().encode({ var t = Theme.encore; t.background = .moving; t.backgroundStrength = 0.8; return t }()),
           let d = encode(t) { party[ThemeStore.themeKey] = d }
        return [
            Profile(id: UUID(), name: "Default", parts: Set(ProfilePart.allCases), values: now),
            Profile(id: UUID(), name: "Work", parts: [.appearance, .sound, .behaviour],
                    values: now.merging(theme("Paper")) { $1 }.merging(eq("Flat", on: false)) { $1 }
                        .merging(set([K.notifiesOnSongChange: false])) { $1 }),
            Profile(id: UUID(), name: "Focus", parts: [.appearance, .layout, .sound],
                    values: now.merging(theme("Midnight")) { $1 }.merging(eq("Late night", on: true)) { $1 }
                        .merging(set([K.playerBarSize: "small"])) { $1 }),
            Profile(id: UUID(), name: "Party", parts: [.appearance, .sound],
                    values: now.merging(party) { $1 }.merging(eq("Bass boost", on: true)) { $1 }
                        .merging(set([K.crossfades: true, K.crossfadeSeconds: 6.0])) { $1 }),
        ]
    }
}

// MARK: - Export and import

/// Every setting, theme, profile, shortcut and preset in one file, for another Mac. Never
/// your sign-in (that's in the Keychain), history, recent searches, the saved queue or caches.
@MainActor
enum SettingsTransfer {
    static let type = UTType(exportedAs: "com.dhimantsoni.encore.settings", conformingTo: .propertyList)

    /// Keys copied; anything else in UserDefaults (window positions, the queue, …) stays.
    static var keys: [String] {
        typealias K = AppSettings.Key
        return ProfilePart.allCases.flatMap(\.keys) + [
            K.startPage, K.keepsRecentSearches, K.addsPlaysToHistory, K.highQuality, K.autoplay, K.prefersSongs,
            K.volumeStep, K.resumesAtLaunch, K.eqPresets, K.sleepFadesOut, K.wordByWordLyrics,
            "shortcuts", "globalShortcuts", "sidebarLayout", "profiles", "currentProfile",
        ]
    }

    static func export(to url: URL) throws {
        let d = UserDefaults.standard
        var settings: [String: Any] = [:]
        for key in keys { if let v = d.object(forKey: key) { settings[key] = v } }
        var themes: [String: Data] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: ThemeStore.folder, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "encoretheme" { themes[f.lastPathComponent] = try? Data(contentsOf: f) }
        let file: [String: Any] = ["format": "Encore settings", "version": 1, "settings": settings, "themes": themes]
        try PropertyListSerialization.data(fromPropertyList: file, format: .xml, options: 0).write(to: url, options: .atomic)
    }

    enum ImportError: LocalizedError {
        case notSettings
        var errorDescription: String? { "This isn't an Encore settings file." }
    }

    static func importFile(from url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let file = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any],
              file["format"] as? String == "Encore settings",
              let settings = file["settings"] as? [String: Any] else { throw ImportError.notSettings }
        let allowed = Set(keys)
        for (key, value) in settings where allowed.contains(key) { UserDefaults.standard.set(value, forKey: key) }
        if let themes = file["themes"] as? [String: Data] {
            try FileManager.default.createDirectory(at: ThemeStore.folder, withIntermediateDirectories: true)
            for (name, data) in themes where name.hasSuffix(".encoretheme") && !name.contains("/") {
                try data.write(to: ThemeStore.folder.appending(path: name), options: .atomic)
            }
        }
    }
}
