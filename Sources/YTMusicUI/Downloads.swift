//
//  Downloads.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/13/26.
//

import Foundation
import Network
import SwiftUI
import PlayerKit
import YTMusicKit

/// Songs saved for offline listening (DESIGN.md → Downloads). They play only inside Encore,
/// like YouTube Music Premium's downloads: the audio sits in Encore's own folder
/// (Application Support/Encore/Downloads) and is never exported as music files.
@MainActor @Observable
public final class DownloadStore {
    /// A downloaded song: what Encore needs to list and play it with no internet.
    struct Song: Codable {
        var track: Track
        var file: String
        var artwork: String?
        var bytes: Int
        var added: Date
        /// Why it's kept: "song" when downloaded on its own, plus every playlist or album
        /// it's downloaded with. Removed from disk once nothing keeps it.
        var reasons: Set<String>
    }

    /// A playlist or album downloaded as a whole; new songs in it download when Encore opens.
    struct Collection: Codable, Identifiable {
        enum Kind: String, Codable { case playlist, album, liked }
        var id: String
        var kind: Kind
        var title: String
        var thumbnails: [Thumbnail]
        var videoIds: [String]
    }

    enum State: Equatable { case none, queued, downloading(Double), done, failed(String) }

    private struct Index: Codable {
        var songs: [String: Song] = [:]
        var collections: [String: Collection] = [:]
    }

    static let wifiOnlyKey = "downloadsWiFiOnly", limitKey = "downloadsLimitGB"

    let folder = AppModel.supportFolder.appendingPathComponent("Downloads")
    /// What the stream resolver reads to play a downloaded song from its file.
    nonisolated let files = DownloadFiles()

    private var index = Index()
    private var queue: [(track: Track, reason: String)] = []
    private var progress: [String: Double] = [:]
    private var failures: [String: String] = [:]
    private(set) var isWaitingForWiFi = false
    private(set) var isFull = false
    private var worker: Task<Void, Never>?
    @ObservationIgnored private var streams: StreamCache?
    @ObservationIgnored private let monitor = NWPathMonitor()
    private var path: NWPath?

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexFile), let saved = try? JSONDecoder().decode(Index.self, from: data) {
            // Drop entries whose file has gone (deleted by hand).
            index = saved
            index.songs = saved.songs.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.value.file).path) }
        }
        publishFiles()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                self?.path = path
                self?.startIfNeeded()
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    /// Called once the player exists: downloads resolve their audio the same way playback does.
    func attach(streams: StreamCache) { self.streams = streams }

    private var indexFile: URL { folder.appendingPathComponent("index.json") }

    // MARK: Asking

    func state(_ videoId: String) -> State {
        if index.songs[videoId] != nil { return .done }
        if let p = progress[videoId] { return .downloading(p) }
        if let why = failures[videoId] { return .failed(why) }
        if queue.contains(where: { $0.track.videoId == videoId }) { return .queued }
        return .none
    }

    func isDownloaded(_ videoId: String) -> Bool { index.songs[videoId] != nil }
    func isCollectionDownloaded(_ id: String) -> Bool { index.collections[id] != nil }
    var hasDownloads: Bool { !index.songs.isEmpty }
    var totalBytes: Int { index.songs.values.reduce(0) { $0 + $1.bytes } }
    var pendingCount: Int { queue.count + progress.count }

    /// The Downloads page's songs: newest first, with artwork from the saved files.
    var tracks: [Track] {
        index.songs.values.sorted { $0.added > $1.added }.map { song -> Track in
            var track = song.track
            if let art = song.artwork { track.thumbnails = [Thumbnail(url: folder.appendingPathComponent(art), width: 544, height: 544)] }
            return track
        }
    }

    // MARK: Changing

    func download(_ tracks: [Track]) {
        for track in tracks { add(track, reason: "song") }
        save()
        startIfNeeded()
    }

    /// Removes songs downloaded on their own; ones a downloaded playlist or album keeps stay.
    func remove(_ tracks: [Track]) {
        for track in tracks {
            queue.removeAll { $0.track.videoId == track.videoId && $0.reason == "song" }
            index.songs[track.videoId]?.reasons.remove("song")
            for (id, c) in index.collections where c.videoIds.contains(track.videoId) {
                // Taking a song out by hand takes it out of its downloaded collections too.
                index.collections[id]?.videoIds.removeAll { $0 == track.videoId }
                index.songs[track.videoId]?.reasons.remove(id)
            }
            failures[track.videoId] = nil
        }
        prune()
    }

    func downloadCollection(id: String, kind: Collection.Kind, title: String, thumbnails: [Thumbnail], tracks: [Track]) {
        index.collections[id] = Collection(id: id, kind: kind, title: title, thumbnails: thumbnails,
                                           videoIds: tracks.map(\.videoId))
        for track in tracks { add(track, reason: id) }
        save()
        startIfNeeded()
    }

    func removeCollection(_ id: String) {
        index.collections[id] = nil
        queue.removeAll { $0.reason == id }
        for key in index.songs.keys { index.songs[key]?.reasons.remove(id) }
        prune()
    }

    func removeAll() {
        forgetFiles(Array(index.songs.keys))
        queue = []
        index = Index()
        failures = [:]
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        save()
    }

    /// Picks up songs added to downloaded playlists and albums since last time, and lets go
    /// of ones taken out of them. Run when Encore opens (online).
    func sync(using ytmusic: YTMusic) async {
        for c in index.collections.values {
            let fresh: [Track]?
            switch c.kind {
            case .playlist: fresh = try? await ytmusic.playlist(c.id, limit: 5000).tracks
            case .album: fresh = try? await ytmusic.album(c.id).tracks
            case .liked: fresh = try? await ytmusic.likedSongs(limit: 5000).tracks
            }
            guard let fresh, !fresh.isEmpty || c.videoIds.isEmpty else { continue }
            let ids = Set(fresh.map(\.videoId))
            for gone in c.videoIds where !ids.contains(gone) { index.songs[gone]?.reasons.remove(c.id) }
            index.collections[c.id]?.videoIds = fresh.map(\.videoId)
            for track in fresh { add(track, reason: c.id) }
        }
        prune()
        startIfNeeded()
    }

    private func add(_ track: Track, reason: String) {
        if index.songs[track.videoId] != nil {
            index.songs[track.videoId]?.reasons.insert(reason)
        } else if !queue.contains(where: { $0.track.videoId == track.videoId }) {
            failures[track.videoId] = nil
            queue.append((track, reason))
        }
    }

    /// Deletes files nothing keeps any more.
    private func prune() {
        let gone = index.songs.filter { $0.value.reasons.isEmpty }.map(\.key)
        forgetFiles(gone)
        for (id, song) in index.songs where song.reasons.isEmpty {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(song.file))
            if let art = song.artwork { try? FileManager.default.removeItem(at: folder.appendingPathComponent(art)) }
            index.songs[id] = nil
        }
        save()
    }

    /// The player may have a deleted file cached as the song's stream; look those songs up afresh.
    private func forgetFiles(_ ids: [String]) {
        guard let streams, !ids.isEmpty else { return }
        Task {
            for id in ids where await streams.cached(id)?.url.isFileURL == true {
                _ = try? await streams.stream(for: id, forceRefresh: true)
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(index) { try? data.write(to: indexFile, options: .atomic) }
        publishFiles()
    }

    private func publishFiles() {
        files.set(index.songs.mapValues { folder.appendingPathComponent($0.file) })
    }

    // MARK: Downloading, one song at a time

    private var limitBytes: Int? {
        let gb = UserDefaults.standard.integer(forKey: Self.limitKey)
        return gb > 0 ? gb * 1_000_000_000 : nil
    }

    private var mayDownload: Bool {
        guard let path, path.status == .satisfied else { return false }
        isWaitingForWiFi = UserDefaults.standard.bool(forKey: Self.wifiOnlyKey) && (path.isExpensive || path.isConstrained)
        isFull = limitBytes.map { totalBytes >= $0 } ?? false
        return !isWaitingForWiFi && !isFull
    }

    /// Called when the Wi-Fi or size setting changes.
    func settingsChanged() { startIfNeeded() }

    private func startIfNeeded() {
        guard worker == nil, !queue.isEmpty, streams != nil, mayDownload else { return }
        worker = Task { [weak self] in
            while let self, let next = self.nextInQueue() {
                await self.fetch(next.track, reason: next.reason)
            }
            self?.worker = nil
        }
    }

    private func nextInQueue() -> (track: Track, reason: String)? {
        guard mayDownload, !queue.isEmpty else { return nil }
        return queue.removeFirst()
    }

    private func fetch(_ track: Track, reason: String) async {
        let id = track.videoId
        progress[id] = 0
        defer { progress[id] = nil }
        do {
            guard let streams else { throw DownloadError.notReady }
            let stream = try await streams.stream(for: id)
            guard !stream.url.isFileURL else { return } // already here
            // AVPlayer can't play YouTube's Opus (WebM); Encore asks for AAC, but check.
            guard stream.codec?.contains("opus") != true, stream.formatId != "251" else { throw DownloadError.format }
            let file = "\(id).m4a"
            let bytes = try await Self.fetchFile(stream, to: folder.appendingPathComponent(file)) { [weak self] p in
                Task { @MainActor in self?.progress[id] = p }
            }
            let art = await saveArtwork(track)
            // It may have been removed while downloading.
            let stillWanted = reason == "song" ? true : index.collections[reason] != nil
            guard stillWanted else { try? FileManager.default.removeItem(at: folder.appendingPathComponent(file)); return }
            index.songs[id] = Song(track: track, file: file, artwork: art, bytes: bytes, added: Date(), reasons: [reason])
            // Others waiting to keep it (a playlist and an album both containing the song).
            for extra in queue where extra.track.videoId == id { index.songs[id]?.reasons.insert(extra.reason) }
            queue.removeAll { $0.track.videoId == id }
            save()
            // Swap the cached streaming link for the file, so the song plays from it from now on.
            _ = try? await streams.stream(for: id, forceRefresh: true)
        } catch {
            failures[id] = (error as? DownloadError)?.message ?? "Couldn't download"
            #if DEBUG
            print("download failed:", id, error); fflush(stdout)
            #endif
        }
    }

    private func saveArtwork(_ track: Track) async -> String? {
        guard let url = ArtworkLoader.url(for: track, points: 272),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        let name = "\(track.videoId).jpg"
        return (try? data.write(to: folder.appendingPathComponent(name))) != nil ? name : nil
    }

    /// Downloads the audio in 4 MB pieces (googlevideo slows single large requests), with the
    /// headers the stream needs. Returns the size.
    nonisolated private static func fetchFile(_ stream: ResolvedStream, to destination: URL,
                                              progress: @escaping @Sendable (Double) -> Void) async throws -> Int {
        let partial = destination.appendingPathExtension("partial")
        FileManager.default.createFile(atPath: partial.path, contents: nil)
        let handle = try FileHandle(forWritingTo: partial)
        defer { try? handle.close() }
        let chunk = 4 << 20
        var offset = 0
        var total: Int?
        repeat {
            var request = URLRequest(url: stream.url, timeoutInterval: 30)
            for (k, v) in stream.httpHeaders { request.setValue(v, forHTTPHeaderField: k) }
            request.setValue("bytes=\(offset)-\(offset + chunk - 1)", forHTTPHeaderField: "Range")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode), !data.isEmpty
            else { throw DownloadError.http }
            try handle.write(contentsOf: data)
            offset += data.count
            if http.statusCode == 200 { total = offset } // the server sent everything at once
            else if total == nil, let range = http.value(forHTTPHeaderField: "Content-Range"),
                    let size = range.split(separator: "/").last.flatMap({ Int($0) }) { total = size }
            if let total { progress(Double(offset) / Double(max(total, 1))) }
            try Task.checkCancellation()
        } while offset < (total ?? 0)
        try? handle.close()
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: partial, to: destination)
        return offset
    }
}

enum DownloadError: Error {
    case notReady, format, http
    var message: String {
        switch self {
        case .notReady: "Encore isn't ready yet"
        case .format: "This song's audio can't be saved"
        case .http: "YouTube didn't send the song"
        }
    }
}

/// The downloaded songs' files, readable from any thread (the resolver runs off the main actor).
final class DownloadFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: URL] = [:]
    func set(_ new: [String: URL]) { lock.withLock { files = new } }
    func file(for videoId: String) -> URL? { lock.withLock { files[videoId] } }
}

/// Plays a downloaded song from its file; everything else goes to the usual resolver.
struct OfflineResolver: StreamResolver {
    let files: DownloadFiles
    let fallback: any StreamResolver

    func resolve(videoId: String) async throws -> ResolvedStream {
        try await resolve(videoId: videoId, prefetching: false)
    }

    func resolve(videoId: String, prefetching: Bool) async throws -> ResolvedStream {
        if let file = files.file(for: videoId), FileManager.default.fileExists(atPath: file.path) {
            #if DEBUG
            print("playing download:", videoId); fflush(stdout)
            #endif
            return ResolvedStream(videoId: videoId, url: file, httpHeaders: [:], formatId: "download",
                                  bitrateKbps: nil, codec: "mp4a", duration: nil)
        }
        return try await fallback.resolve(videoId: videoId, prefetching: prefetching)
    }

    func prepare() { fallback.prepare() }
}

// MARK: - Views

/// A small mark after a song's title: saved, or the download's progress.
struct DownloadMark: View {
    let state: DownloadStore.State

    var body: some View {
        switch state {
        case .done:
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                .help("Downloaded").accessibilityLabel("Downloaded")
        case .downloading(let p):
            ProgressView(value: p).progressViewStyle(.circular).controlSize(.mini).frame(width: 12, height: 12)
                .help("Downloading").accessibilityLabel("Downloading")
        case .queued:
            Image(systemName: "arrow.down.circle.dotted").font(.system(size: 11)).foregroundStyle(.tertiary)
                .help("Waiting to download").accessibilityLabel("Waiting to download")
        case .failed(let why):
            Image(systemName: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(.orange)
                .help(why).accessibilityLabel("Download failed: \(why)")
        case .none:
            EmptyView()
        }
    }
}

/// Settings → Storage → Downloads.
struct DownloadSettings: View {
    let downloads: DownloadStore
    @AppStorage(DownloadStore.wifiOnlyKey) private var wifiOnly = false
    @AppStorage(DownloadStore.limitKey) private var limitGB = 0
    @State private var confirming = false

    var body: some View {
        Section {
            HStack {
                SettingLabel("Downloads", "Songs saved to play without internet. Same quality as streaming.")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: Int64(downloads.totalBytes), countStyle: .file))
                    .foregroundStyle(.secondary)
                Button("Remove all…") { confirming = true }
                    .disabled(!downloads.hasDownloads)
            }
            Toggle(isOn: $wifiOnly) {
                SettingLabel("Only download on Wi-Fi or Ethernet", "Waits while you're on a phone hotspot or a metered network.")
            }
            Picker("Storage limit", selection: $limitGB) {
                Text("No limit").tag(0)
                ForEach([1, 2, 5, 10, 20, 50], id: \.self) { Text("\($0) GB").tag($0) }
            }
        } header: {
            Text("Downloads")
        }
        .onChange(of: wifiOnly) { downloads.settingsChanged() }
        .onChange(of: limitGB) { downloads.settingsChanged() }
        .alert("Remove all downloads?", isPresented: $confirming) {
            Button("Remove", role: .destructive) { downloads.removeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The songs stay in your library and playlists; only the copies on this Mac are deleted.")
        }
    }
}
