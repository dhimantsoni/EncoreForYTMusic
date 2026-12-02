//
//  main.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/2/26.
//

import AppKit
import Foundation
import PlayerKit
import YTMusicKit

// Dev CLI for YTMusicKit.
//
//   swift run ytm-cli search "daft punk" [--filter songs]
//   swift run ytm-cli playlist <playlistId> [--limit 20]
//   swift run ytm-cli queue <videoId> [--radio]
//   swift run ytm-cli lyrics <videoId>
//   swift run ytm-cli login            # reads DevTools request headers from the clipboard
//   swift run ytm-cli login --from headers.txt   (or: pbpaste | swift run ytm-cli login)
//   swift run ytm-cli play <videoId> [--for 60]        # plays it + its radio
//   swift run ytm-cli play --playlist <id> [--for 60]
//      keys (then Enter): n next · p previous · t play/pause · s <sec> seek · r repeat · l queue · q quit
//   swift run ytm-cli whoami | library | liked [--limit 20] | songs [--limit 20]
//
// Auth headers are read from --headers <file> or the saved default below.

let defaultHeadersURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/YTMusicClient/headers.txt")

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]; args.removeSubrange(i...i + 1); return v
}
func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i); return true
}

let headersPath = option("--headers")
let limit = option("--limit").flatMap(Int.init)
let filter = option("--filter").flatMap(SearchFilter.init(rawValue:))
let radio = flag("--radio")
let playlistToPlay = option("--playlist")
let playFor = option("--for").flatMap(Double.init)
let command = args.first ?? "help"
let rest = args.dropFirst().joined(separator: " ")

func loadAuth() throws -> BrowserAuth? {
    let url = headersPath.map { URL(fileURLWithPath: $0) } ?? defaultHeadersURL
    guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    return try BrowserAuth(rawHeaders: raw)
}

func fmt(_ d: TimeInterval?) -> String {
    guard let d else { return "  ?  " }
    let s = Int(d); return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

func line(_ t: Track, _ n: Int) -> String {
    let album = t.album.map { " — \($0.name)" } ?? ""
    let e = t.isExplicit ? " 🅴" : ""
    return String(format: "%3d. ", n) + "\(fmt(t.duration))  \(t.title)\(e) · \(t.artistLine)\(album)  [\(t.videoId)]"
}

func describe(_ r: SearchResult) -> String {
    switch r {
    case .song(let t): "song     \(t.title) · \(t.artistLine)\(t.album.map { " — \($0.name)" } ?? "") \(fmt(t.duration)) [\(t.videoId)]"
    case .video(let t): "video    \(t.title) · \(t.artistLine) \(fmt(t.duration)) [\(t.videoId)]"
    case .episode(let t): "episode  \(t.title) · \(t.artistLine) [\(t.videoId)]"
    case .album(let a): "album    \(a.title) · \(a.artists.map(\.name).joined(separator: ", ")) \(a.year ?? "") [\(a.browseId)]"
    case .artist(let a): "artist   \(a.name) \(a.subtitle ?? "") [\(a.browseId)]"
    case .playlist(let p): "playlist \(p.title) · \(p.authors.map(\.name).joined(separator: ", ")) \(p.subtitle ?? "") [\(p.playlistId)]"
    case .other(let k, let t, let id): "\(k.padding(toLength: 8, withPad: " ", startingAt: 0)) \(t) [\(id ?? "")]"
    }
}

@MainActor
func runPlayer(yt: YTMusic, auth: BrowserAuth?) async throws {
    let cookies = defaultHeadersURL.deletingLastPathComponent().appendingPathComponent("cookies.txt")
    let resolver = try auth.map { try YTDLPResolver(auth: $0, cookiesFile: cookies) } ?? YTDLPResolver()
    let engine = PlayerEngine(streams: StreamCache(resolver: resolver), ytmusic: yt)
    let started = Date()
    var trackStarted = Date()
    engine.onTrackChange = { t in
        trackStarted = Date()
        print("\n▶︎ \(t?.title ?? "-") · \(t?.artistLine ?? "")")
    }

    if let id = playlistToPlay {
        let p = try await yt.playlist(id, limit: 200)
        print("Playlist \(p.title): \(p.tracks.count) tracks")
        engine.play(p.tracks)
    } else {
        let wq = try await yt.watchQueue(videoId: rest)
        guard let first = wq.tracks.first else { print("Nothing to play."); return }
        try await engine.playRadio(for: first)
        print("Radio queue: \(engine.queue.count) tracks")
    }

    final class Commands: @unchecked Sendable { var lines: [String] = []; let lock = NSLock() }
    let commands = Commands()
    Thread.detachNewThread {
        while let l = readLine() { commands.lock.lock(); commands.lines.append(l); commands.lock.unlock() }
    }

    var lastState = engine.state
    var lastPrint = Date.distantPast
    var lastStream: String?
    while true {
        try await Task.sleep(for: .milliseconds(250))
        let pending = commands.lock.withLock { let p = commands.lines; commands.lines = []; return p }
        for c in pending {
            let parts = c.split(separator: " ")
            switch parts.first {
            case "n": engine.next()
            case "p": engine.previous()
            case "t": engine.togglePlayPause()
            case "s": if parts.count > 1, let v = Double(parts[1]) { engine.seek(to: v) }
            case "r": engine.repeatMode = RepeatMode.allCases[(RepeatMode.allCases.firstIndex(of: engine.repeatMode)! + 1) % 3]; print("repeat: \(engine.repeatMode)")
            case "l": for (i, e) in engine.queue.enumerated() { print("\(i == engine.currentIndex ? "▶︎" : " ") \(i + 1). \(e.track.title) · \(e.track.artistLine)") }
            case "q": engine.stop(); return
            default: break
            }
        }
        if let s = engine.currentStream, s.videoId != lastStream {
            lastStream = s.videoId
            print(String(format: "  stream ready after %.1fs: itag %@ %@ %.0f kbps", Date().timeIntervalSince(trackStarted),
                         s.formatId, s.codec ?? "", s.bitrateKbps ?? 0))
        }
        if engine.state != lastState || Date().timeIntervalSince(lastPrint) > 5 {
            lastState = engine.state
            lastPrint = Date()
            print("  [\(engine.state)] \(fmt(engine.currentTime)) / \(fmt(engine.duration))  queue \((engine.currentIndex ?? 0) + 1)/\(engine.queue.count)")
        }
        if let playFor, Date().timeIntervalSince(started) > playFor { engine.stop(); return }
    }
}

do {
    let auth = try loadAuth()
    let yt = YTMusic(auth: auth)
    switch command {
    case "search":
        let page = try await yt.search(rest, filter: filter)
        page.items.forEach { print(describe($0)) }
        if let c = page.continuation {
            let more = try await yt.searchMore(continuation: c)
            print("… page 2: \(more.items.count) more, next page: \(more.continuation != nil)")
        }
    case "playlist":
        let p = try await yt.playlist(rest, limit: limit)
        print("\(p.title) — \(p.authors.map(\.name).joined(separator: ", "))\n\(p.subtitle ?? "") | \(p.secondSubtitle ?? "")")
        p.tracks.enumerated().forEach { print(line($1, $0 + 1)) }
    case "queue":
        let q = try await yt.watchQueue(videoId: rest, radio: radio)
        print("playlistId=\(q.playlistId ?? "-") lyrics=\(q.lyricsBrowseId ?? "-") more=\(q.continuation != nil)")
        q.tracks.enumerated().forEach { print(line($1, $0 + 1)) }
        if let c = q.continuation {
            let more = try await yt.watchQueueMore(continuation: c)
            print("… continuation: \(more.items.count) more tracks")
        }
    case "lyrics":
        let q = try await yt.watchQueue(videoId: rest)
        guard let id = q.lyricsBrowseId, let l = try await yt.lyrics(browseId: id) else { print("No lyrics."); break }
        if l.isTimed {
            for line in l.lines {
                print(String(format: "[%d:%05.2f] ", Int(line.start) / 60, line.start.truncatingRemainder(dividingBy: 60)) + line.text)
            }
        } else {
            print(l.text)
        }
        print("\n(\(l.isTimed ? "timed" : "plain")\(l.source.map { ", \($0)" } ?? ""))")
    case "login":
        // Read from the clipboard, a file, or piped stdin — not typed/pasted stdin: macOS
        // terminals cap a line at 1024 bytes in canonical mode, and cookie lines are longer.
        let raw: String
        if let file = option("--from") {
            raw = try String(contentsOfFile: file, encoding: .utf8)
        } else if isatty(STDIN_FILENO) == 0 {
            raw = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
        } else {
            guard let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty else {
                throw YTMusicError.invalidAuth("clipboard is empty — copy the request headers first")
            }
            print("Reading request headers from the clipboard…")
            raw = clip
        }
        let a = try BrowserAuth(rawHeaders: raw)
        let info = try await YTMusic(auth: a).accountInfo()
        let url = headersPath.map { URL(fileURLWithPath: $0) } ?? defaultHeadersURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try raw.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        print("Signed in as \(info.name) \(info.handle ?? ""). Saved to \(url.path)")
    case "play":
        try await runPlayer(yt: yt, auth: auth)
    case "whoami":
        let i = try await yt.accountInfo()
        print("\(i.name) \(i.handle ?? "")")
    case "library":
        let pls = try await yt.libraryPlaylists()
        print("Playlists (\(pls.count)):"); pls.forEach { print("  \($0.title) · \($0.subtitle ?? "") [\($0.playlistId)]") }
        let albums = try await yt.libraryAlbums()
        print("Albums (\(albums.count)):"); albums.prefix(15).forEach { print("  \($0.title) · \($0.artists.map(\.name).joined(separator: ", ")) \($0.year ?? "")") }
        let artists = try await yt.libraryArtists()
        print("Artists (\(artists.count)):"); artists.prefix(15).forEach { print("  \($0.name) \($0.subtitle ?? "")") }
    case "liked":
        let p = try await yt.likedSongs(limit: limit)
        print("\(p.title): \(p.tracks.count) loaded | \(p.secondSubtitle ?? "")")
        p.tracks.enumerated().forEach { print(line($1, $0 + 1)) }
    case "songs":
        let ts = try await yt.librarySongs(limit: limit)
        print("Library songs: \(ts.count)")
        ts.enumerated().forEach { print(line($1, $0 + 1)) }
    default:
        print("Commands: search, playlist, queue, lyrics, login, whoami, library, liked, songs (see Sources/ytm-cli/main.swift)")
    }
} catch {
    FileHandle.standardError.write(Data("❌ \(error)\n".utf8))
    exit(1)
}
