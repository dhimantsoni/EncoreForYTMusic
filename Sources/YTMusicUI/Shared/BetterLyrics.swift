//
//  BetterLyrics.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import Foundation
import Security
import YTMusicKit

/// Word-by-word lyrics from Better Lyrics (https://betterlyrics.org, docs at
/// docs.betterlyrics.org), used only when Settings → Playback → Word-by-word lyrics is on.
/// It's keyed on the song as YouTube Music names it (title, artists, album, length), so
/// Encore sends exactly those. Songs it has cached need no key; others need the
/// listener's own API key, kept in the Keychain.
enum BetterLyrics {
    static let endpoint = URL(string: "https://api.betterlyrics.org/getLyrics")!
    static let credit = "Source: Better Lyrics"
    static let enabledKey = "wordByWordLyrics"

    enum Failure: Error { case rateLimited(until: Date), unavailable }

    /// Not before this time after a 429 (Retry-After): Encore keeps YouTube Music's lyrics until then.
    nonisolated(unsafe) private static var pausedUntil: Date?
    private static let lock = NSLock()

    /// The song's word-timed lyrics, or nil when Better Lyrics doesn't have them (or has
    /// only line timing, which YouTube Music already gives).
    static func lyrics(for track: Track, duration: TimeInterval, key: String?) async throws -> TimedLyrics? {
        if let until = lock.withLock({ pausedUntil }), until > Date() { throw Failure.rateLimited(until: until) }
        let names = track.artists.map(\.name)
        // As YouTube Music writes the artists; then just the first, when there are several.
        var tries = [names.joined(separator: ", ")]
        if names.count > 1, let first = names.first { tries.append(first) }
        for artist in tries {
            if let ttml = try await fetch(track: track, artist: artist, duration: duration, key: key) {
                guard let lyrics = TimedLyrics(ttml: ttml, source: credit), lyrics.isWordTimed else { return nil }
                return lyrics
            }
        }
        return nil
    }

    /// The TTML for one try, or nil when it isn't there (401 means uncached without a key).
    private static func fetch(track: Track, artist: String, duration: TimeInterval, key: String?) async throws -> String? {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "s", value: track.title),
            URLQueryItem(name: "a", value: artist),
            URLQueryItem(name: "al", value: track.album?.name ?? ""),
            URLQueryItem(name: "d", value: String(Int(duration.rounded()))),
            URLQueryItem(name: "videoId", value: track.videoId),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let key, !key.isEmpty { request.setValue(key, forHTTPHeaderField: "X-API-Key") }

        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        switch http?.statusCode {
        case 200:
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let ttml = json?["ttml"] as? String, !ttml.isEmpty else { return nil }
            return ttml
        case 401, 404:
            return nil
        case 429:
            let wait = (http?.value(forHTTPHeaderField: "Retry-After")).flatMap(TimeInterval.init) ?? 60
            let until = Date().addingTimeInterval(min(max(wait, 5), 3600))
            lock.withLock { pausedUntil = until }
            throw Failure.rateLimited(until: until)
        default:
            throw Failure.unavailable
        }
    }

    /// Better Lyrics asks apps to say who they are.
    private static var userAgent: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        return "Encore/\(version) (https://github.com/dhimantsoni/EncoreForYTMusic)"
    }

    // MARK: API key (Keychain)

    private static let keychainQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.dhimantsoni.Encore.BetterLyrics",
        kSecAttrAccount as String: "api-key",
    ]

    /// The listener's Better Lyrics API key, if they entered one.
    static var apiKey: String? {
        var query = keychainQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the key (or deletes it when empty). Returns false if the Keychain refused.
    @discardableResult
    static func setAPIKey(_ key: String?) -> Bool {
        SecItemDelete(keychainQuery as CFDictionary)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return true }
        var item = keychainQuery
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrLabel as String] = "Encore: Better Lyrics API key"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
