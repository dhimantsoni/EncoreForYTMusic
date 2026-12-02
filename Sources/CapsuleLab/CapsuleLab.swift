//
//  CapsuleLab.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit
import YTMusicUI

/// A bare window for designing the capsule player against real songs.
/// Run with `swift run CapsuleLab`. Click a song to play it with its radio.
@main
struct CapsuleLab: App {
    @State private var model = LabModel()

    init() {
        // A SwiftPM executable starts as a background process; make it a normal app.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApp.activate() }
    }

    var body: some Scene {
        WindowGroup("Capsule Lab") {
            LabView(model: model)
                .frame(minWidth: 860, minHeight: 560)
                .task { await model.load() }
        }
        // Content runs under the title bar, so the now-playing view can cover the whole
        // window with its controls beside the traffic lights.
        .windowStyle(.hiddenTitleBar)
    }
}

@MainActor @Observable
final class LabModel {
    var engine: PlayerEngine?
    var lyrics: LyricsStore?
    var sections: [(title: String, tracks: [Track])] = []
    var status = "Loading…"
    /// LAB_EXPANDED=1 opens the now-playing view once a song starts (for snapshots);
    /// LAB_EXPANDED=lyrics or =queue opens it with that panel.
    var expanded = false

    func load() async {
        do {
            let headers = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/YTMusicClient/headers.txt")
            let auth = (try? String(contentsOf: headers, encoding: .utf8)).flatMap { try? BrowserAuth(rawHeaders: $0) }
            let yt = YTMusic(auth: auth)
            let resolver = try auth.map {
                try YTDLPResolver(auth: $0, cookiesFile: headers.deletingLastPathComponent().appendingPathComponent("cookies.txt"))
            } ?? YTDLPResolver()
            engine = PlayerEngine(streams: StreamCache(resolver: resolver), ytmusic: yt)
            lyrics = LyricsStore(ytmusic: yt)

            if auth != nil, let liked = try? await yt.likedSongs(limit: 25) {
                sections.append(("Liked music", liked.tracks))
            }
            // Covers with very different colors, to judge the artwork accent.
            for q in ["Blinding Lights The Weeknd", "Coldplay Yellow", "Random Access Memories Daft Punk",
                      "Billie Eilish Ocean Eyes", "Arijit Singh Tum Hi Ho"] {
                let page = try await yt.search(q, filter: .songs)
                let songs = page.items.prefix(3).compactMap { if case .song(let t) = $0 { t } else { nil } }
                sections.append((q, songs))
            }
            status = ""
            // LAB_AUTOPLAY=<section>:<row> starts a song without clicking (for screenshots).
            if let spec = ProcessInfo.processInfo.environment["LAB_AUTOPLAY"] {
                let p = spec.split(separator: ":").compactMap { Int($0) }
                if p.count == 2, sections.indices.contains(p[0]), sections[p[0]].tracks.indices.contains(p[1]) {
                    try? await engine?.playRadio(for: sections[p[0]].tracks[p[1]])
                }
                if ProcessInfo.processInfo.environment["LAB_EXPANDED"] != nil { expanded = true }
            }
            // LAB_SNAPSHOT=<dir> writes the window to PNGs every few seconds (for design review).
            if let dir = ProcessInfo.processInfo.environment["LAB_SNAPSHOT"] {
                for i in 1...6 {
                    try? await Task.sleep(for: .seconds(4))
                    guard let view = NSApp.windows.first(where: \.isVisible)?.contentView?.superview,
                          let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: dir).appendingPathComponent("lab-\(i).png"))
                }
            }
        } catch {
            status = "Couldn't load: \(error)"
        }
    }
}

struct LabView: View {
    @Bindable var model: LabModel
    @State private var lyricsOpen = false
    @State private var queueOpen = false

    var body: some View {
        ZStack(alignment: .bottom) {
            List {
                if !model.status.isEmpty {
                    Text(model.status).foregroundStyle(.secondary)
                }
                ForEach(model.sections.indices, id: \.self) { i in
                    Section(model.sections[i].title) {
                        ForEach(model.sections[i].tracks) { track in
                            row(track)
                        }
                    }
                }
            }
            .contentMargins(.bottom, 96, for: .scrollContent)
            .contentMargins(.top, 28, for: .scrollContent)

            if let engine = model.engine {
                MiniPlayerCapsule(engine: engine, isLyricsOpen: $lyricsOpen, isQueueOpen: $queueOpen) {
                    model.expanded = true
                }
                .frame(maxWidth: 760)
                .padding(.horizontal, 32)
                .padding(.bottom, 18)
            }
        }
        .overlay {
            if model.expanded, let engine = model.engine {
                // Grows up out of the capsule at the bottom of the window.
                NowPlayingView(engine: engine, lyrics: model.lyrics, isLyricsOpen: $lyricsOpen, isQueueOpen: $queueOpen) {
                    model.expanded = false
                }
                .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea()
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: model.expanded)
        .onChange(of: model.expanded) { _, open in
            let panel = ProcessInfo.processInfo.environment["LAB_EXPANDED"]
            if open, panel == "lyrics" { lyricsOpen = true }
            if open, panel == "queue" { queueOpen = true }
        }
    }

    private func row(_ track: Track) -> some View {
        Button {
            Task { try? await model.engine?.playRadio(for: track) }
        } label: {
            HStack(spacing: 12) {
                ArtworkView(track: track, size: 40, cornerRadius: 5)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).lineLimit(1)
                    Text(track.artistLine).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if model.engine?.currentTrack?.videoId == track.videoId {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
    }
}
