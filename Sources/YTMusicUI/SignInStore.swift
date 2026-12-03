//
//  SignInStore.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import Foundation
import YTMusicKit

/// Where Encore's YouTube sign-in comes from: Safari's own cookies, read as they are
/// whenever they change (so Safari keeps them fresh and Encore keeps no copy). Reading
/// them needs Full Disk Access. Sign-ins saved by `ytm-cli login` (headers.txt) are
/// still used until Safari's works, then deleted.
final class SignInStore: @unchecked Sendable {
    enum Status: Equatable {
        /// Encore can't read Safari's cookies: Full Disk Access is off.
        case needsAccess
        /// Safari isn't signed in to YouTube, or the listener signed out in Encore.
        case signedOut
        case safari
        /// A sign-in saved by `ytm-cli login`.
        case saved
    }

    static let safariCookies = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies")
    /// Safari's own user agent, to match the cookies.
    static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    private static let signedOutKey = "signedOutOfSafari"

    private let lock = NSLock()
    private let savedHeaders: URL
    private let savedCookies: URL
    private var saved: BrowserAuth?
    private var signedOut: Bool
    private var readDate: Date?
    private var safari: BrowserAuth?
    private var safariReadable = true

    init(folder: URL) {
        savedHeaders = folder.appendingPathComponent("headers.txt")
        savedCookies = folder.appendingPathComponent("cookies.txt")
        saved = (try? String(contentsOf: savedHeaders, encoding: .utf8)).flatMap { try? BrowserAuth(rawHeaders: $0) }
        signedOut = UserDefaults.standard.bool(forKey: Self.signedOutKey)
    }

    /// The sign-in for the next request. Re-reads Safari's cookies only when the file changed.
    func auth() -> BrowserAuth? {
        lock.withLock {
            guard !signedOut else { return nil }
            refreshSafari()
            return safari ?? saved
        }
    }

    var status: Status {
        lock.withLock {
            if signedOut { return .signedOut }
            refreshSafari()
            if safari != nil { return .safari }
            if saved != nil { return .saved }
            return safariReadable ? .signedOut : .needsAccess
        }
    }

    /// Whether Encore may read Safari's cookies (Full Disk Access).
    var canReadSafari: Bool {
        lock.withLock {
            readDate = nil
            refreshSafari()
            return safariReadable
        }
    }

    /// The cookies file for yt-dlp when the sign-in is a saved one (Safari's go straight to yt-dlp).
    var savedCookiesFile: URL? { lock.withLock { saved != nil ? savedCookies : nil } }

    /// Starts using Safari's sign-in again (after Sign out).
    func signIn() {
        lock.withLock {
            signedOut = false
            readDate = nil
        }
        UserDefaults.standard.set(false, forKey: Self.signedOutKey)
    }

    /// Stops using any sign-in and deletes saved ones. Safari itself stays signed in.
    func signOut() {
        lock.withLock {
            signedOut = true
            forgetSaved()
        }
        UserDefaults.standard.set(true, forKey: Self.signedOutKey)
    }

    // MARK: Reading Safari

    /// Call with the lock held.
    private func refreshSafari() {
        let date = (try? FileManager.default.attributesOfItem(atPath: Self.safariCookies.path))?[.modificationDate] as? Date
        guard date == nil || date != readDate else { return }
        readDate = date
        do {
            let data = try Data(contentsOf: Self.safariCookies)
            safariReadable = true
            let cookies = Self.youtubeCookies(in: data)
            safari = cookies.contains { $0.name == "SAPISID" || $0.name == "__Secure-3PAPISID" }
                ? try? BrowserAuth(cookie: cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "),
                                   userAgent: Self.safariUserAgent)
                : nil
            // Safari's sign-in works: the plain-text copy isn't needed any more.
            if safari != nil, saved != nil { forgetSaved() }
        } catch {
            let denied = (error as NSError).underlyingErrors.contains { ($0 as NSError).code == Int(EPERM) }
                || (error as NSError).code == NSFileReadNoPermissionError
            safariReadable = !denied
            safari = nil
        }
    }

    /// Call with the lock held.
    private func forgetSaved() {
        saved = nil
        try? FileManager.default.removeItem(at: savedHeaders)
        try? FileManager.default.removeItem(at: savedCookies)
    }

    struct Cookie: Equatable {
        var domain: String
        var name: String
        var value: String
    }

    /// The unexpired youtube.com cookies in Safari's Cookies.binarycookies.
    ///
    /// Format: "cook", page count and page sizes (big-endian), then pages; each page lists
    /// cookie offsets, and each cookie (little-endian) has offsets to its domain, name,
    /// path and value strings, and its expiry in seconds since 2001.
    static func youtubeCookies(in data: Data, now: Date = Date()) -> [Cookie] {
        let bytes = [UInt8](data)
        func be32(_ i: Int) -> Int? {
            guard i >= 0, i + 4 <= bytes.count else { return nil }
            return Int(bytes[i]) << 24 | Int(bytes[i + 1]) << 16 | Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
        }
        func le32(_ i: Int) -> Int? {
            guard i >= 0, i + 4 <= bytes.count else { return nil }
            return Int(bytes[i]) | Int(bytes[i + 1]) << 8 | Int(bytes[i + 2]) << 16 | Int(bytes[i + 3]) << 24
        }
        func double(_ i: Int) -> Double? {
            guard i >= 0, i + 8 <= bytes.count else { return nil }
            var raw: UInt64 = 0
            for k in 0..<8 { raw |= UInt64(bytes[i + k]) << (8 * UInt64(k)) }
            return Double(bitPattern: raw)
        }
        func string(_ start: Int, limit: Int) -> String? {
            guard start >= 0, start < limit else { return nil }
            guard let end = bytes[start..<limit].firstIndex(of: 0) else { return nil }
            return String(decoding: bytes[start..<end], as: UTF8.self)
        }

        guard bytes.count >= 8, bytes[0..<4].elementsEqual("cook".utf8), let pageCount = be32(4) else { return [] }
        var cookies: [Cookie] = []
        var pageStart = 8 + 4 * pageCount
        for p in 0..<pageCount {
            guard let pageSize = be32(8 + 4 * p) else { break }
            defer { pageStart += pageSize }
            guard let count = le32(pageStart + 4) else { continue }
            for c in 0..<count {
                guard let offset = le32(pageStart + 8 + 4 * c) else { continue }
                let start = pageStart + offset
                guard let size = le32(start), size > 48, start + size <= bytes.count,
                      let domainAt = le32(start + 16), let nameAt = le32(start + 20), let valueAt = le32(start + 28),
                      let expiry = double(start + 40) else { continue }
                let limit = start + size
                guard let domain = string(start + domainAt, limit: limit),
                      domain == "youtube.com" || domain.hasSuffix(".youtube.com"),
                      let name = string(start + nameAt, limit: limit),
                      let value = string(start + valueAt, limit: limit),
                      Date(timeIntervalSinceReferenceDate: expiry) > now else { continue }
                cookies.append(Cookie(domain: domain, name: name, value: value))
            }
        }
        // One value per name; the site-wide (.youtube.com) one wins.
        var seen = Set<String>()
        return cookies.sorted { $0.domain.hasPrefix(".") && !$1.domain.hasPrefix(".") }
            .filter { seen.insert($0.name).inserted }
    }
}
