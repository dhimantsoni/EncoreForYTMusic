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
            PlaybackSettings(settings: model.settings)
                .tabItem { Label("Playback", systemImage: "play.circle") }
                .tag("playback")
            AccountSettings(model: model)
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
                .tag("account")
            StorageSettings(model: model)
                .tabItem { Label("Storage", systemImage: "internaldrive") }
                .tag("storage")
        }
        .frame(width: 520)
    }
}

/// A setting's name with a short grey line under it.
private struct SettingLabel: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    let model: AppModel

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Picker("Start on", selection: $settings.startsOnLastPage) {
                Text("Home").tag(false)
                Text("Last page").tag(true)
            }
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
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: settings.keepsRecentSearches) { _, keep in if !keep { model.clearRecentSearches() } }
    }
}

// MARK: - Playback

private struct PlaybackSettings: View {
    @Bindable var settings: AppSettings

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
                            Text("1 s").font(.system(size: 11)).foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Text("12 s").font(.system(size: 11)).foregroundStyle(.secondary)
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
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Account

private struct AccountSettings: View {
    let model: AppModel

    private enum Status: Equatable { case checking, working, failed, signedOut }
    @State private var account: AccountInfo?
    @State private var status = Status.checking
    @State private var showsSignInSteps = false
    @State private var confirmsSignOut = false
    @State private var signOutError: String?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    avatar
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account?.name ?? (status == .signedOut ? "Not signed in" : "YouTube Music account"))
                            .font(.system(size: 14, weight: .semibold))
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    badge
                }
            }
            Section {
                HStack {
                    SettingLabel(status == .signedOut ? "Sign in" : "Sign in again",
                                 "Sign-ins expire every few weeks. Shows the Terminal steps.")
                    Spacer()
                    Button(status == .signedOut ? "Sign in…" : "Sign in again…") { showsSignInSteps = true }
                }
                if status != .signedOut {
                    HStack {
                        SettingLabel("Sign out", "Deletes the saved sign-in from this Mac.")
                        Spacer()
                        Button("Sign out", role: .destructive) { confirmsSignOut = true }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .task { await check() }
        .sheet(isPresented: $showsSignInSteps) { SignInSteps() }
        .confirmationDialog("Sign out of YouTube Music on this Mac?", isPresented: $confirmsSignOut) {
            Button("Sign out", role: .destructive) { signOut() }
        } message: {
            Text("Encore forgets the saved sign-in. Reopen Encore to finish; sign in again from Terminal.")
        }
        .alert("Couldn't sign out", isPresented: Binding(get: { signOutError != nil }, set: { if !$0 { signOutError = nil } })) {
        } message: {
            Text(signOutError ?? "")
        }
    }

    private var subtitle: String {
        switch status {
        case .checking: "Checking the sign-in…"
        case .working: [account?.handle, "Signed in"].compactMap { $0 }.joined(separator: " · ")
        case .failed: "The sign-in has expired or can't be reached."
        case .signedOut: model.signedOutPendingRestart ? "Reopen Encore to finish signing out." : "Sign in to see your library."
        }
    }

    @ViewBuilder private var avatar: some View {
        if let account, !account.thumbnails.isEmpty {
            ThumbnailView(thumbnails: account.thumbnails, size: 44, cornerRadius: 22)
        } else {
            Circle().fill(.quaternary).frame(width: 44, height: 44)
                .overlay {
                    Text(initials).font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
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
        guard model.isSignedIn, !model.signedOutPendingRestart else { status = .signedOut; return }
        do {
            account = try await model.ytmusic.accountInfo()
            status = .working
        } catch {
            status = .failed
        }
    }

    private func signOut() {
        do {
            try model.signOut()
            account = nil
            status = .signedOut
        } catch {
            signOutError = error.localizedDescription
        }
    }
}

private struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.15)))
    }
}

/// How to sign in: copy a request's headers from the browser, then save them from Terminal.
private struct SignInSteps: View {
    @Environment(\.dismiss) private var dismiss
    private let command = "cd ~/Developer/YTMusicClient && swift run ytm-cli login"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in to YouTube Music").font(.system(size: 15, weight: .semibold))
            step(1, "In your browser, open music.youtube.com while signed in.")
            step(2, "Open the developer tools, then Network. Click any “browse” request and copy its request headers.")
            step(3, "In Terminal, run this. It reads the headers from the clipboard and saves the sign-in on this Mac:")
            HStack {
                Text(command)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
            }
            .padding(.leading, 22)
            step(4, "Quit and reopen Encore.")
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number).").monospacedDigit().foregroundStyle(.secondary)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Storage

private struct StorageSettings: View {
    let model: AppModel

    @State private var streamCount: Int?
    @State private var artworkBytes = URLCache.shared.currentDiskUsage
    @State private var tool: (path: String, version: String)?
    @State private var update: UpdateCheck = .idle

    private enum UpdateCheck: Equatable { case idle, checking, upToDate, available(String), failed }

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
            Section {
                HStack {
                    SettingLabel("yt-dlp", tool.map { "\(($0.path as NSString).abbreviatingWithTildeInPath) · version \($0.version)" }
                                 ?? "Not found. Encore looks in \(YTDLPResolver.searchPaths.joined(separator: ", ")).")
                    Spacer()
                    Button("Check for updates") { Task { await checkForUpdates() } }
                        .disabled(tool == nil || update == .checking)
                }
                updateRow
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .task {
            await refreshStreams()
            tool = await Self.findTool()
        }
    }

    @ViewBuilder private var updateRow: some View {
        switch update {
        case .idle: EmptyView()
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .upToDate: Label("yt-dlp is up to date.", systemImage: "checkmark.circle").foregroundStyle(.secondary)
        case .failed: Text("Couldn't reach GitHub to check.").foregroundStyle(.secondary)
        case .available(let latest):
            VStack(alignment: .leading, spacing: 6) {
                Text("Version \(latest) is available. To update, run this in Terminal:")
                Text(updateCommand)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
    }

    /// Homebrew installs update with brew; the standalone binary updates itself.
    private var updateCommand: String {
        guard let path = tool?.path else { return "" }
        return path.hasPrefix("/opt/homebrew") || path.hasPrefix("/usr/local/Cellar") ? "brew upgrade yt-dlp" : "\(path) -U"
    }

    private func refreshStreams() async {
        streamCount = await model.engine.streams.count
    }

    /// The first yt-dlp on Encore's search paths, and what `--version` says.
    private static func findTool() async -> (path: String, version: String)? {
        guard let url = YTDLPResolver.searchPaths.map({ URL(fileURLWithPath: $0).appendingPathComponent("yt-dlp") })
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { return nil }
        let version = await Task.detached { () -> String? in
            let p = Process()
            p.executableURL = url
            p.arguments = ["--version"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
        return (url.path, version ?? "unknown")
    }

    /// Reads yt-dlp's latest release from GitHub (public, signed out). Installs nothing.
    private func checkForUpdates() async {
        update = .checking
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let latest = json["tag_name"] as? String else { update = .failed; return }
        update = latest == tool?.version ? .upToDate : .available(latest)
    }
}
