//
//  EncoreIntents.swift
//  Encore
//
//  Created by Dhimant Soni on 12/6/26.
//

import AppIntents
import YTMusicUI

// Siri and Shortcuts (DESIGN.md → Siri and Shortcuts). Siri's built-in phrases must name the
// app ("… in Encore"); in the Shortcuts app any of these can be given a phrase of your own.

/// The running app's model. Intents run in Encore's process; if Siri started Encore for
/// this, the window may still be opening, so wait a moment for it.
@MainActor
private func model() async throws -> AppModel {
    for _ in 0..<50 {
        if let model = AppModel.current { return model }
        try await Task.sleep(for: .milliseconds(100))
    }
    throw VoiceError.nothingPlaying
}

// MARK: - Playlists

/// One of your YouTube Music playlists (Liked music included).
struct PlaylistEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistQuery()

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct PlaylistQuery: EntityStringQuery {
    @MainActor
    private func all() async throws -> [PlaylistEntity] {
        let model = try await model()
        if model.playlists.isEmpty { await model.load() }
        return model.voicePlaylists.map { PlaylistEntity(id: $0.id, title: $0.title) }
    }

    func entities(for identifiers: [String]) async throws -> [PlaylistEntity] {
        try await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [PlaylistEntity] {
        try await all().filter { $0.title.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [PlaylistEntity] { try await all() }
}

// MARK: - Playing

struct PlayMusicIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Music"
    static let description = IntentDescription("Searches YouTube Music and plays the top song, album, artist or playlist.")

    @Parameter(title: "Song, album, artist or playlist", requestValueDialog: "What would you like to play?")
    var query: String

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$query)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await model().playSearch(query))")
    }
}

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play Playlist"
    static let description = IntentDescription("Plays one of your playlists, or Liked music.")

    @Parameter(title: "Playlist", requestValueDialog: "Which playlist?")
    var playlist: PlaylistEntity

    @Parameter(title: "Shuffle", default: false)
    var shuffle: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$playlist)") { \.$shuffle }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await model().playPlaylist(id: playlist.id, shuffled: shuffle))")
    }
}

struct StartRadioIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Start Radio"
    static let description = IntentDescription("Starts a radio from the song that's playing.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await model().startRadioFromCurrentSong())")
    }
}

// MARK: - Controls

struct PauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Pause"
    @MainActor func perform() async throws -> some IntentResult {
        try await model().pausePlayback()
        return .result()
    }
}

struct ResumeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume"
    @MainActor func perform() async throws -> some IntentResult {
        try await model().resumePlayback()
        return .result()
    }
}

struct NextSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song"
    @MainActor func perform() async throws -> some IntentResult {
        try await model().skipToNext()
        return .result()
    }
}

struct PreviousSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Song"
    @MainActor func perform() async throws -> some IntentResult {
        try await model().skipToPrevious()
        return .result()
    }
}

// MARK: - The playing song

struct LikeSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Like Current Song"
    static let description = IntentDescription("Likes the song that's playing.")
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await model().likeCurrentSong())")
    }
}

struct DislikeSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Dislike Current Song"
    static let description = IntentDescription("Dislikes the song that's playing and skips it.")
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await model().dislikeCurrentSong())")
    }
}

struct AddToPlaylistIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Current Song to Playlist"
    static let description = IntentDescription("Adds the song that's playing to one of your playlists.")

    @Parameter(title: "Playlist", requestValueDialog: "Which playlist?")
    var playlist: PlaylistEntity

    static var parameterSummary: some ParameterSummary { Summary("Add the current song to \(\.$playlist)") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(try await model().addCurrentSong(toPlaylist: playlist.id, title: playlist.title))")
    }
}

struct NowPlayingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Playing"
    static let description = IntentDescription("Says the song that's playing.")
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let text = try await model().describeNowPlaying()
        return .result(value: text, dialog: "\(text)")
    }
}

// MARK: - Siri phrases

/// Up to ten; Previous Song is in Shortcuts only.
// MARK: - Profiles and themes

/// One of your Encore profiles (Settings → Profiles).
struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Profile"
    static let defaultQuery = ProfileQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProfileQuery: EntityStringQuery {
    @MainActor
    private func all() async throws -> [ProfileEntity] {
        try await model().profiles.profiles.map { ProfileEntity(id: $0.id.uuidString, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [ProfileEntity] {
        try await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ProfileEntity] {
        try await all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [ProfileEntity] { try await all() }
}

struct SwitchProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Encore Profile"
    static let description = IntentDescription("Switches Encore to one of your profiles.")

    @Parameter(title: "Profile") var profile: ProfileEntity

    static var parameterSummary: some ParameterSummary { Summary("Switch Encore to \(\.$profile)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await model()
        if let id = UUID(uuidString: profile.id) { model.profiles.switchTo(id) }
        return .result(dialog: "Encore is using \(profile.name).")
    }
}

/// A theme: Encore's own (Encore, Midnight, Paper) or one you saved.
struct ThemeEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Theme"
    static let defaultQuery = ThemeQuery()

    let id: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(id)") }
}

struct ThemeQuery: EntityStringQuery {
    @MainActor
    private func all() async throws -> [ThemeEntity] {
        let themes = try await model().themes
        return (Theme.presets.map(\.name) + themes.saved.map(\.name)).map(ThemeEntity.init(id:))
    }

    func entities(for identifiers: [String]) async throws -> [ThemeEntity] {
        try await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ThemeEntity] {
        try await all().filter { $0.id.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [ThemeEntity] { try await all() }
}

struct SetThemeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Encore Theme"
    static let description = IntentDescription("Changes Encore's theme.")

    @Parameter(title: "Theme") var theme: ThemeEntity

    static var parameterSummary: some ParameterSummary { Summary("Set Encore's theme to \(\.$theme)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model().themes.select(theme.id)
        return .result(dialog: "Encore's theme is \(theme.id).")
    }
}

/// System Settings → Focus → Focus filters → Encore: a profile while that Focus is on.
/// When the Focus ends, macOS runs this again with no profile, and Encore goes back.
struct EncoreFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Encore Profile"
    static let description = IntentDescription("Switches Encore to a profile while this Focus is on.")

    @Parameter(title: "Profile") var profile: ProfileEntity?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(profile?.name ?? "Choose a profile")")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await model()
        model.profiles.focusChanged(to: profile.flatMap { UUID(uuidString: $0.id) })
        return .result()
    }
}

/// Siri's phrases (macOS allows ten). Dislike Song is still a Shortcuts action; give it a
/// phrase of your own there.
struct EncoreShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayMusicIntent(), phrases: [
            "Play music in \(.applicationName)",
            "Play something in \(.applicationName)",
            "Search \(.applicationName)",
        ], shortTitle: "Play Music", systemImageName: "play.circle")
        AppShortcut(intent: PlayPlaylistIntent(), phrases: [
            "Play \(\.$playlist) in \(.applicationName)",
            "Play my \(\.$playlist) playlist in \(.applicationName)",
            "Play a playlist in \(.applicationName)",
        ], shortTitle: "Play Playlist", systemImageName: "music.note.list")
        AppShortcut(intent: PauseIntent(), phrases: ["Pause \(.applicationName)"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: ResumeIntent(), phrases: ["Resume \(.applicationName)"],
                    shortTitle: "Resume", systemImageName: "play.fill")
        AppShortcut(intent: NextSongIntent(), phrases: [
            "Next song in \(.applicationName)",
            "Skip this song in \(.applicationName)",
        ], shortTitle: "Next Song", systemImageName: "forward.fill")
        AppShortcut(intent: LikeSongIntent(), phrases: [
            "Like this song in \(.applicationName)",
            "Like the song in \(.applicationName)",
        ], shortTitle: "Like Song", systemImageName: "heart")
        AppShortcut(intent: StartRadioIntent(), phrases: [
            "Start a radio in \(.applicationName)",
            "Start radio in \(.applicationName)",
        ], shortTitle: "Start Radio", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: AddToPlaylistIntent(), phrases: [
            "Add this song to \(\.$playlist) in \(.applicationName)",
            "Add this song to a playlist in \(.applicationName)",
        ], shortTitle: "Add to Playlist", systemImageName: "text.badge.plus")
        AppShortcut(intent: SwitchProfileIntent(), phrases: [
            "Switch \(.applicationName) to \(\.$profile)",
            "Use the \(\.$profile) profile in \(.applicationName)",
            "Switch \(.applicationName) profile",
        ], shortTitle: "Switch Profile", systemImageName: "person.2.crop.square.stack")
        AppShortcut(intent: NowPlayingIntent(), phrases: [
            "What's playing in \(.applicationName)",
            "What song is this in \(.applicationName)",
        ], shortTitle: "What's Playing", systemImageName: "music.note")
    }
}
