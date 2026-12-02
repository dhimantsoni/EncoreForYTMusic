//
//  main.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/2/26.
//

import Foundation
import AVFoundation

// Phase 1 spike: prove that yt-dlp (URL resolver) + AVPlayer (native playback) works.
//
// Usage:
//   swift run ytm-spike <videoId|url> [--browser safari|chrome|firefox|brave|edge]
//                                     [--cookies-file /path/cookies.txt]
//                                     [--seconds 20] [--no-play]

struct SpikeError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

struct Options {
    var target = ""
    var browser: String?
    var cookiesFile: String?
    var seconds = 20
    var play = true
}

func parseArgs() throws -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--browser":
            guard !args.isEmpty else { throw SpikeError("--browser needs a value") }
            o.browser = args.removeFirst()
        case "--cookies-file":
            guard !args.isEmpty else { throw SpikeError("--cookies-file needs a value") }
            o.cookiesFile = args.removeFirst()
        case "--seconds":
            guard !args.isEmpty, let n = Int(args.removeFirst()) else { throw SpikeError("--seconds needs a number") }
            o.seconds = n
        case "--no-play":
            o.play = false
        default:
            o.target = a
        }
    }
    guard !o.target.isEmpty else {
        throw SpikeError("Usage: ytm-spike <videoId|url> [--browser safari] [--cookies-file f] [--seconds 20] [--no-play]")
    }
    return o
}

/// Runs yt-dlp and returns (stdout, stderr, exit code).
func runYTDLP(_ arguments: [String]) throws -> (Data, String, Int32) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["yt-dlp"] + arguments

    var env = ProcessInfo.processInfo.environment
    // ~/.local/bin holds yt-dlp and deno (yt-dlp needs a JS runtime for YouTube's challenge).
    let localBin = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path
    env["PATH"] = "\(localBin):/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
    p.environment = env

    let out = Pipe()
    let err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()

    // Drain stderr on a background queue so a full pipe can't deadlock us.
    var errData = Data()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global().async {
        errData = err.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }
    let outData = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    group.wait()
    return (outData, String(decoding: errData, as: UTF8.self), p.terminationStatus)
}

struct Resolved {
    let url: URL
    let formatID: String
    let abr: Double?
    let ext: String
    let title: String
    let headers: [String: String]
}

func resolve(_ o: Options) throws -> Resolved {
    let pageURL = o.target.hasPrefix("http")
        ? o.target
        : "https://music.youtube.com/watch?v=\(o.target)"

    var args = [
        "-J", "--no-playlist", "--no-warnings",
        // Prefer 256k AAC (Premium), then 128k AAC, then any m4a, then anything audio-only.
        "-f", "141/140/bestaudio[ext=m4a]/bestaudio",
    ]
    if let f = o.cookiesFile { args += ["--cookies", f] }
    else if let b = o.browser { args += ["--cookies-from-browser", b] }
    args.append(pageURL)

    let (data, stderr, code) = try runYTDLP(args)
    guard code == 0 else {
        throw SpikeError("yt-dlp failed (exit \(code)):\n\(stderr)")
    }
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw SpikeError("Unexpected yt-dlp JSON output")
    }

    let chosen = (root["requested_downloads"] as? [[String: Any]])?.first ?? root
    guard let urlString = chosen["url"] as? String, let url = URL(string: urlString) else {
        throw SpikeError("No stream URL found in yt-dlp output")
    }
    return Resolved(
        url: url,
        formatID: chosen["format_id"] as? String ?? "?",
        abr: chosen["abr"] as? Double,
        ext: chosen["ext"] as? String ?? "?",
        title: root["title"] as? String ?? "(unknown title)",
        headers: chosen["http_headers"] as? [String: String] ?? [:]
    )
}

func play(_ r: Resolved, seconds: Int) async throws {
    // Passing the headers yt-dlp used (User-Agent etc.) avoids 403s from googlevideo.
    let asset = AVURLAsset(url: r.url, options: ["AVURLAssetHTTPHeaderFieldsKey": r.headers])
    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    player.play()

    var reachedPlayback = false
    for tick in 0..<(seconds * 2) {
        try await Task.sleep(nanoseconds: 500_000_000)
        if item.status == .failed {
            throw SpikeError("AVPlayer failed: \(item.error?.localizedDescription ?? "unknown error")\n\(String(describing: item.error))")
        }
        let t = player.currentTime().seconds
        if t > 2 { reachedPlayback = true }
        if tick % 2 == 1 {
            print(String(format: "  t=%5.1fs  status=%@  rate=%.1f", t,
                         item.status == .readyToPlay ? "ready" : "loading",
                         player.rate))
        }
        let dur = item.duration.seconds
        if dur.isFinite, t >= dur - 0.5 { break }
    }
    player.pause()
    print(reachedPlayback ? "\n✅ Playback worked." : "\n⚠️  Player never advanced past 2s — no audio played.")
}

do {
    let o = try parseArgs()
    print("Resolving with yt-dlp…")
    let started = Date()
    let r = try resolve(o)
    let took = Date().timeIntervalSince(started)
    print("""
    Title:   \(r.title)
    Format:  itag \(r.formatID)  \(r.ext)  \(r.abr.map { String(format: "%.0f kbps", $0) } ?? "? kbps")
    Resolve: \(String(format: "%.1fs", took))
    Host:    \(r.url.host ?? "?")
    """)
    if o.play {
        print("Playing for up to \(o.seconds)s…")
        try await play(r, seconds: o.seconds)
    }
} catch {
    FileHandle.standardError.write(Data("❌ \(error)\n".utf8))
    exit(1)
}
