//
//  SettingsView.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// Encore → Settings (⌘,): General, Playback, Account and Storage (DESIGN.md → Settings).
public struct SettingsView: View {
    let model: AppModel

    /// The tab last shown, reopened next time.
    @AppStorage("settingsTab") private var tab = "general"

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        TabView(selection: $tab) {
            GeneralSettings(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag("general")
            AppearanceSettings(themes: model.themes)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
                .tag("appearance")
            LayoutSettings(model: model)
                .tabItem { Label("Layout", systemImage: "sidebar.left") }
                .tag("layout")
            PlaybackSettings(settings: model.settings, lyrics: model.lyrics)
                .tabItem { Label("Playback", systemImage: "play.circle") }
                .tag("playback")
            SoundSettings(settings: model.settings, timer: model.sleepTimer)
                .tabItem { Label("Sound", systemImage: "slider.vertical.3") }
                .tag("sound")
            ProfileSettings(profiles: model.profiles)
                .tabItem { Label("Profiles", systemImage: "person.2.crop.square.stack") }
                .tag("profiles")
            ShortcutSettings(shortcuts: model.shortcuts)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
                .tag("shortcuts")
            AccountSettings(model: model)
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag("account")
            StorageSettings(model: model)
                .tabItem { Label("Storage", systemImage: "internaldrive") }
                .tag("storage")
        }
        .frame(width: 560)
        .themed(model.themes.theme)
    }
}

/// A setting's name with a short grey line under it.
struct SettingLabel: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).themeFont(11).foregroundStyle(.secondary)
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    let model: AppModel
    @AppStorage(DiscordPresence.key) private var showsDiscordStatus = false

    var body: some View {
        @Bindable var settings = model.settings
        @Bindable var updater = model.updater
        Form {
            Toggle(isOn: $settings.showsExplicit) {
                SettingLabel("Show explicit songs", "When off, songs marked E are hidden from lists.")
            }
            HStack {
                Toggle(isOn: $settings.keepsRecentSearches) {
                    SettingLabel("Keep recent searches", "The last 10, on this Mac only.")
                }
                Button("Clear") { model.clearRecentSearches() }
                    .disabled(model.recentSearches.isEmpty)
            }
            Toggle(isOn: $settings.addsPlaysToHistory) {
                SettingLabel("Add songs you play to your YouTube history",
                             "After 10 seconds of a song. YouTube uses your history for Home and your mixes.")
            }
            Section("When you close the window") {
                Toggle(isOn: $settings.quitsOnClose) {
                    SettingLabel("Quit Encore", "When off, the music keeps playing and clicking Encore in the Dock brings the window back.")
                }
            }
            Section("Hide") {
                Toggle(isOn: $settings.hidesVideos) {
                    SettingLabel("Music videos", "Left out of Home, Explore, search, artist pages and lists. Searching for Videos still finds them.")
                }
                Toggle(isOn: $settings.hidesPodcasts) {
                    SettingLabel("Podcasts", "Podcasts and episodes are left out the same way.")
                }
            }
            Section {
                Toggle("Removing songs from a playlist", isOn: $settings.asksBeforeRemovingSongs)
                Toggle("Removing from your library", isOn: $settings.asksBeforeRemovingFromLibrary)
            } header: {
                Text("Ask before")
            } footer: {
                Text("Deleting a playlist always asks.").foregroundStyle(.secondary)
            }
            Section("Notifications") {
                Toggle(isOn: $settings.notifiesOnSongChange) {
                    SettingLabel("Show a notification when the song changes", "With the artwork. macOS asks for permission the first time.")
                }
                Toggle("Only when Encore isn't in front", isOn: $settings.notifiesOnlyInBackground)
                    .disabled(!settings.notifiesOnSongChange)
            }
            Section {
                Toggle(isOn: $showsDiscordStatus) {
                    SettingLabel("Show what you're playing on Discord", "“Listening to Encore” with the song, artist and time left. Needs the Discord app open; hidden while paused.")
                }
            } header: {
                Text("Discord")
            }
            Section("Updates") {
                Toggle(isOn: $updater.checksAutomatically) {
                    SettingLabel("Check for updates automatically", "Once a day, including pre-releases.")
                }
                LabeledContent("Version") {
                    HStack {
                        Text(AppUpdater.version).foregroundStyle(.secondary).textSelection(.enabled)
                        Button("Check now") { updater.checkForUpdates() }
                            .disabled(!updater.canCheck)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .onChange(of: settings.keepsRecentSearches) { _, keep in if !keep { model.clearRecentSearches() } }
    }
}

// MARK: - Playback

private struct PlaybackSettings: View {
    @Bindable var settings: AppSettings
    let lyrics: LyricsStore

    /// The Better Lyrics API key as typed; saved to the Keychain on Return or when Settings closes.
    @State private var apiKey = ""
    @State private var savedKey = ""

    var body: some View {
        Form {
            Section {
                Picker(selection: $settings.highQuality) {
                    Text("High · 256 kbps").tag(true)
                    Text("Normal · 128 kbps").tag(false)
                } label: {
                    SettingLabel("Audio quality", "High uses about twice the data. Applies from the next song.")
                }
                Toggle(isOn: $settings.autoplay) {
                    SettingLabel("Autoplay", "Similar songs keep playing after your queue.")
                }
                Toggle(isOn: $settings.prefersSongs) {
                    SettingLabel("Prefer songs over music videos", "Plays the audio-only version when there is one.")
                }
                Picker("Volume step (⌘↑ ⌘↓)", selection: $settings.volumeStep) {
                    Text("5%").tag(0.05)
                    Text("10%").tag(0.1)
                    Text("20%").tag(0.2)
                }
            }
            Section("Songs") {
                Picker("Double-click a song", selection: $settings.doubleClick) {
                    Text("Plays the list from there").tag(DoubleClickAction.list)
                    Text("Plays only that song").tag(DoubleClickAction.song)
                }
                Toggle(isOn: $settings.skipsDisliked) {
                    SettingLabel("Skip songs you disliked", "They're passed over in albums, playlists and autoplay, unless you pick one yourself.")
                }
                Toggle(isOn: $settings.resumesAtLaunch) {
                    SettingLabel("Resume where you left off", "At launch, the last song, its position and your queue come back, paused.")
                }
            }
            Section("Lyrics") {
                LabeledContent("Text size") {
                    HStack(spacing: 8) {
                        Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                        Slider(value: Binding(get: { Double(settings.lyricsTextSize) },
                                              set: { settings.lyricsTextSize = Int($0.rounded()) }),
                               in: 0...4, step: 1)
                            .frame(width: 140)
                        Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
                    }
                }
                Picker("Alignment", selection: $settings.lyricsAlignment) {
                    Text("Left").tag(LyricsAlignment.left)
                    Text("Center").tag(LyricsAlignment.center)
                }
                .pickerStyle(.segmented)
                Picker("Line being sung", selection: $settings.lyricsHighlight) {
                    Text("White").tag(LyricsHighlight.white)
                    Text("Accent color").tag(LyricsHighlight.accent)
                    Text("From artwork").tag(LyricsHighlight.artwork)
                }
                .pickerStyle(.segmented)
                LabeledContent("Blur other lines") {
                    Slider(value: Binding(get: { Double(settings.lyricsBlur) },
                                          set: { settings.lyricsBlur = Int($0.rounded()) }),
                           in: 0...3, step: 1)
                        .frame(width: 196)
                }
                Picker(selection: $settings.lyricsExtra) {
                    Text("Nothing").tag(LyricsExtra.none)
                    Text("Romanization").tag(LyricsExtra.romanization)
                    Text("Translation").tag(LyricsExtra.translation)
                } label: {
                    SettingLabel("Under each line",
                                 "Romanization spells lyrics in other scripts (Hindi, Japanese, …) in Latin letters. Translation uses Apple's on-device translation into your Mac's language; macOS may ask to download the language first. Nothing is sent anywhere.")
                }
                Toggle(isOn: $settings.wordByWordLyrics) {
                    SettingLabel("Word-by-word lyrics",
                                 "Words light up as they're sung, from Better Lyrics. Sends each song's title, artist, album and length to Better Lyrics; when it doesn't have a song, YouTube Music's lyrics are used.")
                }
                if settings.wordByWordLyrics {
                    LabeledContent {
                        SecureField("Optional", text: $apiKey)
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .frame(width: 200)
                            .onSubmit(saveKey)
                    } label: {
                        SettingLabel("Better Lyrics API key",
                                     "Not needed for most songs. With a key, songs Better Lyrics hasn't loaded before work too. Kept in your Keychain.")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .onAppear {
            savedKey = BetterLyrics.apiKey ?? ""
            apiKey = savedKey
        }
        .onDisappear(perform: saveKey)
        .onChange(of: settings.wordByWordLyrics) { lyrics.reset() }
    }

    private func saveKey() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key != savedKey, BetterLyrics.setAPIKey(key) else { return }
        savedKey = key
        lyrics.reset()
    }
}

// MARK: - Account

private struct AccountSettings: View {
    let model: AppModel

    private enum Status: Equatable { case checking, working, failed, signedOut }
    @State private var account: AccountInfo?
    @State private var status = Status.checking
    @State private var confirmsSignOut = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    avatar
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account?.name ?? (status == .signedOut ? "Not signed in" : "YouTube Music account"))
                            .themeFont(14, .semibold)
                        Text(subtitle).themeFont(11).foregroundStyle(.secondary)
                    }
                    Spacer()
                    badge
                }
            }
            Section {
                if status == .signedOut {
                    SafariSignInFlow(model: model)
                } else {
                    if model.signIn.status == .saved { SafariSignInFlow(model: model) } // move to Safari's sign-in
                    HStack {
                        SettingLabel("Sign out", "Encore stops using your sign-in. Safari stays signed in.")
                        Spacer()
                        Button("Sign out", role: .destructive) { confirmsSignOut = true }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .task(id: model.signInChanges) { await check() }
        .confirmationDialog("Sign out of YouTube Music in Encore?", isPresented: $confirmsSignOut) {
            Button("Sign out", role: .destructive) { model.signOut() }
        } message: {
            Text("Your library and playlists leave Encore until you sign in again. Safari stays signed in.")
        }
    }

    private var subtitle: String {
        switch status {
        case .checking: "Checking the sign-in…"
        case .working:
            [account?.handle, model.signIn.status == .safari ? "Signed in with Safari" : "Signed in"]
                .compactMap { $0 }.joined(separator: " · ")
        case .failed: "The sign-in has expired or YouTube can't be reached."
        case .signedOut: "Sign in to see your library."
        }
    }

    @ViewBuilder private var avatar: some View {
        if let account, !account.thumbnails.isEmpty {
            ThumbnailView(thumbnails: account.thumbnails, size: 44, cornerRadius: 22)
        } else {
            Circle().fill(.quaternary).frame(width: 44, height: 44)
                .overlay {
                    Text(initials).themeFont(15, .semibold).foregroundStyle(.secondary)
                }
        }
    }

    private var initials: String {
        guard let name = account?.name else { return "" }
        return name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    @ViewBuilder private var badge: some View {
        switch status {
        case .checking: ProgressView().controlSize(.small)
        case .working: StatusBadge(text: "Working", color: .green)
        case .failed: StatusBadge(text: "Expired", color: .red)
        case .signedOut: EmptyView()
        }
    }

    /// Asks YouTube who's signed in, which is also the check that the sign-in still works.
    private func check() async {
        guard model.isSignedIn else { account = nil; status = .signedOut; return }
        status = .checking
        do {
            account = try await model.ytmusic.accountInfo()
            status = .working
        } catch {
            status = .failed
        }
    }
}

private struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).themeFont(11, .medium)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.15)))
    }
}

// MARK: - Storage

private struct StorageSettings: View {
    let model: AppModel

    @State private var streamCount: Int?
    @State private var artworkBytes = URLCache.shared.currentDiskUsage
    @State private var tool: Tools.Tool?
    @State private var update: UpdateCheck = .idle

    private enum UpdateCheck: Equatable {
        case idle, checking, upToDate, available(String), installing(String), installed(String), failed(String)
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    SettingLabel("Stream cache", "Song links looked up recently, so they start faster.")
                    Spacer()
                    Text(streamCount.map { $0 == 1 ? "1 song" : "\($0) songs" } ?? "…").foregroundStyle(.secondary)
                    Button("Clear cache") {
                        Task { await model.engine.streams.removeAll(); await refreshStreams() }
                    }
                    .disabled(streamCount == 0)
                }
                HStack {
                    SettingLabel("Artwork cache", "Covers and artist photos.")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: Int64(artworkBytes), countStyle: .file))
                        .foregroundStyle(.secondary)
                    Button("Clear") {
                        URLCache.shared.removeAllCachedResponses()
                        artworkBytes = URLCache.shared.currentDiskUsage
                    }
                    .disabled(artworkBytes == 0)
                }
            }
            DownloadSettings(downloads: model.downloads)
            Section {
                HStack {
                    SettingLabel("yt-dlp", toolDetail)
                    Spacer()
                    Button(tool == nil ? "Install yt-dlp" : "Check for updates") { Task { await checkForUpdates() } }
                        .disabled(isBusy)
                }
                updateRow
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .task {
            await refreshStreams()
            await refreshTool()
        }
    }

    /// Which yt-dlp plays songs, and where it came from.
    private var toolDetail: String {
        guard let tool else { return "Not installed. Encore needs it to play songs." }
        let origin = switch tool.source {
        case .bundled: "Bundled with Encore"
        case .updated: "Updated by Encore"
        case .installed: (tool.url.path as NSString).abbreviatingWithTildeInPath
        }
        let runtime = Tools.deno != nil ? " · with bundled deno" : ""
        return "\(origin) · version \(tool.version ?? "unknown")\(runtime)"
    }

    private var isBusy: Bool {
        switch update {
        case .checking, .installing: true
        default: false
        }
    }

    @ViewBuilder private var updateRow: some View {
        switch update {
        case .idle: EmptyView()
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .upToDate: Label("yt-dlp is up to date.", systemImage: "checkmark.circle").foregroundStyle(.secondary)
        case .failed(let message): Text(message).foregroundStyle(.secondary)
        case .available(let latest):
            HStack {
                Text("Version \(latest) is available.")
                Spacer()
                Button("Install update") { Task { await install(latest) } }
                    .buttonStyle(.borderedProminent)
            }
        case .installing(let version):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Installing version \(version)…").foregroundStyle(.secondary)
            }
        case .installed(let version):
            Label("Installed version \(version). It's used from the next song.", systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        }
    }

    private func refreshStreams() async {
        streamCount = await model.engine.streams.count
    }

    private func refreshTool() async {
        guard var found = Tools.ytdlp else { tool = nil; return }
        if found.version == nil { found.version = await Tools.version(of: found.url) }
        tool = found
    }

    /// Reads yt-dlp's latest release from GitHub (public, signed out); installs it if missing.
    private func checkForUpdates() async {
        update = .checking
        guard let latest = try? await Tools.latestYTDLP() else {
            update = .failed("Couldn't reach GitHub to check.")
            return
        }
        if tool == nil { await install(latest) } else { update = latest == tool?.version ? .upToDate : .available(latest) }
    }

    /// Downloads, verifies and installs `version`, then plays the next songs with it.
    private func install(_ version: String) async {
        update = .installing(version)
        do {
            try await Tools.installYTDLP(version)
            model.settings.refreshResolver()
            await refreshTool()
            update = .installed(version)
        } catch {
            update = .failed(error.localizedDescription)
        }
    }
}

extension View {
    /// A Settings tab as tall as its content, but never taller than the screen: longer
    /// tabs scroll instead of running off the bottom.
    func settingsPage() -> some View {
        let screen = NSScreen.main?.visibleFrame.height ?? 800
        return frame(maxHeight: screen - 140).fixedSize(horizontal: false, vertical: true)
    }
}

/// Crossfade settings (Settings → Sound).
struct CrossfadeSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section("Crossfade") {
            Toggle(isOn: $settings.crossfades) {
                SettingLabel("Crossfade songs", "The next song fades in while the current one fades out.")
            }
            Group {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Length")
                        Spacer()
                        Text(settings.crossfadeSeconds == 1 ? "1 second" : "\(Int(settings.crossfadeSeconds)) seconds")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.crossfadeSeconds, in: 1...12, step: 1) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("1 s").themeFont(11).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("12 s").themeFont(11).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $settings.keepsAlbumsGapless) {
                    SettingLabel("Keep albums gapless",
                                 "No crossfade between songs that follow on in the same album, so live albums and DJ mixes stay seamless.")
                }
                Toggle(isOn: $settings.crossfadesOnSkip) {
                    SettingLabel("Crossfade when skipping", "Next and Previous fade quickly (1 s) instead of cutting.")
                }
            }
            .disabled(!settings.crossfades)
        }
    }
}
