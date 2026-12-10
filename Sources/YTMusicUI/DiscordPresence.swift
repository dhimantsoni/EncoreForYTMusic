//
//  DiscordPresence.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import Foundation
import PlayerKit
import YTMusicKit

/// Settings → General → Discord: shows "Listening to Encore" with the song on your Discord
/// profile. Talks to the Discord app on this Mac over its local socket (Rich Presence); nothing
/// is hosted and nothing goes to Discord when the switch is off or the app isn't open.
@MainActor
final class DiscordPresence {
    static let key = "showsDiscordStatus"
    /// The "Encore" application on discord.com/developers; its name is what friends see.
    private static let clientID = "1580669620791148616"

    private let engine: PlayerEngine
    private var socket: Int32 = -1
    private var timer: Timer?
    private var lastSent: String?        // what Discord currently shows, to send only changes
    private var lastStart: Date?         // when the song started, by the last update
    private var retryAfter = Date.distantPast

    init(engine: PlayerEngine) {
        self.engine = engine
        // Every 2 seconds: cheap (compares a few values) and catches pause, seek and song changes.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private var isOn: Bool { UserDefaults.standard.bool(forKey: Self.key) }

    private func tick() {
        guard isOn, let track = engine.currentTrack, engine.isPlaying else {
            // Off, nothing playing or paused: clear the status (once), then let go of the socket.
            if lastSent != nil { send(activity: nil) }
            if !isOn { disconnect() }
            return
        }
        let start = Date().addingTimeInterval(-engine.currentTime)
        let key = "\(track.videoId)"
        // A seek moves the start time; small drift between ticks doesn't count.
        let moved = lastStart.map { abs($0.timeIntervalSince(start)) > 3 } ?? true
        guard key != lastSent || moved else { return }
        lastStart = start
        send(activity: activity(track, start: start), key: key)
    }

    private func activity(_ track: Track, start: Date) -> [String: Any] {
        let artists = track.artists.map(\.name).joined(separator: ", ")
        var a: [String: Any] = [
            "type": 2, // "Listening to"
            "details": clip(track.title),
            "state": clip(artists.isEmpty ? "YouTube Music" : artists),
            "buttons": [["label": "Listen on YouTube Music", "url": "https://music.youtube.com/watch?v=\(track.videoId)"]],
        ]
        var timestamps: [String: Any] = ["start": Int(start.timeIntervalSince1970 * 1000)]
        if let length = engine.duration ?? track.duration, length > 0 {
            timestamps["end"] = Int(start.addingTimeInterval(length).timeIntervalSince1970 * 1000)
        }
        a["timestamps"] = timestamps
        var assets: [String: Any] = ["small_image": "encore", "small_text": "Encore"]
        if let art = track.thumbnails.max(by: { ($0.width ?? 0) < ($1.width ?? 0) })?.url, art.scheme == "https" {
            // YouTube's artwork links name their size (…=w120-h120-…); ask for a sharper one.
            assets["large_image"] = art.absoluteString.replacingOccurrences(
                of: #"=w\d+-h\d+"#, with: "=w512-h512", options: .regularExpression)
            assets["large_text"] = clip(track.album?.name ?? track.title)
        } else {
            assets["large_image"] = "encore"
        }
        a["assets"] = assets
        return a
    }

    /// Discord rejects fields shorter than 2 or longer than 128 characters.
    private func clip(_ s: String) -> String {
        let t = s.count > 128 ? String(s.prefix(127)) + "…" : s
        return t.count < 2 ? t + "  " : t
    }

    // MARK: - Discord's local socket

    private func send(activity: [String: Any]?, key: String? = nil) {
        guard connect() else { return }
        let payload: [String: Any] = [
            "cmd": "SET_ACTIVITY",
            "args": ["pid": Int(ProcessInfo.processInfo.processIdentifier), "activity": (activity as Any?) ?? NSNull()],
            "nonce": UUID().uuidString,
        ]
        if write(op: 1, payload) {
            lastSent = key
            if activity == nil { lastStart = nil }
            _ = readFrame() // the reply; keeps the socket's buffer empty
        } else {
            disconnect()
        }
    }

    private func connect() -> Bool {
        if socket >= 0 { return true }
        guard Date() >= retryAfter else { return false }
        retryAfter = Date().addingTimeInterval(15) // Discord not open: try again in a while
        let folders = [ProcessInfo.processInfo.environment["TMPDIR"], NSTemporaryDirectory(), "/tmp/"].compactMap { $0 }
        for folder in folders {
            for n in 0..<10 {
                let path = (folder as NSString).appendingPathComponent("discord-ipc-\(n)")
                guard FileManager.default.fileExists(atPath: path) else { continue }
                let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
                guard fd >= 0 else { continue }
                var on: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                var timeout = timeval(tv_sec: 2, tv_usec: 0)
                setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
                var addr = sockaddr_un()
                addr.sun_family = sa_family_t(AF_UNIX)
                let bytes = Array(path.utf8.prefix(MemoryLayout.size(ofValue: addr.sun_path) - 1))
                withUnsafeMutableBytes(of: &addr.sun_path) { raw in
                    for (i, b) in bytes.enumerated() { raw[i] = b }
                }
                let ok = withUnsafePointer(to: &addr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
                    }
                }
                if !ok { close(fd); continue }
                socket = fd
                // Handshake; Discord answers with READY.
                if write(op: 0, ["v": 1, "client_id": Self.clientID]), let reply = readFrame(),
                   (reply["evt"] as? String) == "READY" {
                    #if DEBUG
                    print("discord: connected (\(path))")
                    #endif
                    retryAfter = .distantPast
                    lastSent = nil
                    return true
                }
                disconnect()
            }
        }
        return false
    }

    private func disconnect() {
        if socket >= 0 { close(socket) }
        socket = -1
        lastSent = nil
        lastStart = nil
    }

    /// A frame: opcode and length (both little-endian 32-bit), then the JSON.
    private func write(op: UInt32, _ json: [String: Any]) -> Bool {
        guard socket >= 0, let body = try? JSONSerialization.data(withJSONObject: json) else { return false }
        var frame = Data()
        withUnsafeBytes(of: op.littleEndian) { frame.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(body.count).littleEndian) { frame.append(contentsOf: $0) }
        frame.append(body)
        return frame.withUnsafeBytes { Darwin.write(socket, $0.baseAddress, frame.count) == frame.count }
    }

    private func readFrame() -> [String: Any]? {
        var header = [UInt8](repeating: 0, count: 8)
        guard recv(socket, &header, 8, MSG_WAITALL) == 8 else { return nil }
        let length = Int(UInt32(header[4]) | UInt32(header[5]) << 8 | UInt32(header[6]) << 16 | UInt32(header[7]) << 24)
        guard length > 0, length < 1 << 20 else { return nil }
        var body = [UInt8](repeating: 0, count: length)
        guard recv(socket, &body, length, MSG_WAITALL) == length else { return nil }
        let reply = try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any]
        #if DEBUG
        if let reply, (reply["evt"] as? String) == "ERROR" { print("discord: \(reply["data"] ?? reply)") }
        #endif
        return reply
    }
}
