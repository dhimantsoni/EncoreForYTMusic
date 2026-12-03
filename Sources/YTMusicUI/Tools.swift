//
//  Tools.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import CryptoKit
import Foundation
import PlayerKit

/// The yt-dlp and deno Encore runs (DESIGN.md → Bundled tools). Release builds carry both in
/// Encore.app/Contents/Helpers (scripts/make-dmg.sh puts them there). yt-dlp updates from
/// Settings go to Application Support/Encore/bin, since the app's own copy can't change
/// without breaking its signature; the newer of the two wins. Without either (debug builds),
/// Encore uses the ones installed on the Mac.
enum Tools {
    enum Source: Equatable { case updated, bundled, installed }

    struct Tool: Equatable {
        var url: URL
        var version: String?
        var source: Source
    }

    static let helpers = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers")
    /// The bundled tools' version files (Helpers may hold only signed programs).
    static let bundledVersions = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources")
    static let updates = AppModel.supportFolder.appendingPathComponent("bin")

    /// The yt-dlp to run: the newer of an update and the bundled copy, else an installed one.
    static var ytdlp: Tool? {
        let updated = tool(in: updates, versions: updates, "yt-dlp", .updated)
        let bundled = tool(in: helpers, versions: bundledVersions, "yt-dlp", .bundled)
        if let updated, let bundled {
            // Versions are dates ("2026.11.23"), so they compare as text.
            return (updated.version ?? "") >= (bundled.version ?? "") ? updated : bundled
        }
        if let found = updated ?? bundled { return found }
        return YTDLPResolver.searchPaths.lazy
            .map { URL(fileURLWithPath: $0).appendingPathComponent("yt-dlp") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
            .map { Tool(url: $0, version: nil, source: .installed) }
    }

    /// The bundled deno, passed to yt-dlp explicitly; nil means yt-dlp finds one on its PATH.
    static var deno: URL? { tool(in: helpers, versions: bundledVersions, "deno", .bundled)?.url }

    /// A tool and its version, written in `versions` as "<name>.version".
    private static func tool(in folder: URL, versions: URL, _ name: String, _ source: Source) -> Tool? {
        let url = folder.appendingPathComponent(name)
        guard FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        let version = try? String(contentsOf: versions.appendingPathComponent(name + ".version"), encoding: .utf8)
        return Tool(url: url, version: version?.trimmingCharacters(in: .whitespacesAndNewlines), source: source)
    }

    /// Arguments that point yt-dlp at the bundled deno, when there is one.
    static var runtimeArguments: [String] {
        deno.map { ["--js-runtimes", "deno:" + $0.path] } ?? []
    }

    // MARK: Updating yt-dlp

    enum UpdateError: LocalizedError {
        case download, checksum
        var errorDescription: String? {
            switch self {
            case .download: "Couldn't download the update. Check your connection and try again."
            case .checksum: "The download didn't match yt-dlp's published checksum, so it wasn't installed."
            }
        }
    }

    /// The latest yt-dlp release's version (its tag), read from GitHub signed out.
    static func latestYTDLP() async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String else { throw UpdateError.download }
        return tag
    }

    /// Downloads yt-dlp's macOS build for `version` from its official release, checks it
    /// against the release's SHA2-256SUMS, and installs it in Application Support/Encore/bin.
    static func installYTDLP(_ version: String) async throws {
        let base = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/download/\(version)/")!
        guard let (sums, _) = try? await URLSession.shared.data(from: base.appendingPathComponent("SHA2-256SUMS")),
              let (binary, response) = try? await URLSession.shared.data(from: base.appendingPathComponent("yt-dlp_macos")),
              (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
        let expected = String(decoding: sums, as: UTF8.self).split(separator: "\n")
            .first { $0.hasSuffix(" yt-dlp_macos") }?.split(separator: " ").first.map(String.init)
        let actual = SHA256.hash(data: binary).map { String(format: "%02x", $0) }.joined()
        guard let expected, expected.lowercased() == actual else { throw UpdateError.checksum }

        try FileManager.default.createDirectory(at: updates, withIntermediateDirectories: true)
        let target = updates.appendingPathComponent("yt-dlp")
        try binary.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        try version.write(to: updates.appendingPathComponent("yt-dlp.version"), atomically: true, encoding: .utf8)
    }

    /// What `yt-dlp --version` says, for installed copies with no version file.
    static func version(of url: URL) async -> String? {
        await Task.detached { () -> String? in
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
    }
}
