//
//  ArtworkLoader.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import YTMusicKit

/// Loads and caches artwork images, and the accent color picked from each one.
@MainActor
public final class ArtworkLoader {
    public static let shared = ArtworkLoader()

    private let images = NSCache<NSURL, NSImage>()
    private var accents: [URL: NSColor?] = [:]
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]

    init() { images.countLimit = 300 }

    /// Artwork for `track`, sized for `points` (fetched at 2x for Retina).
    public func image(for track: Track, points: CGFloat) async -> NSImage? {
        guard let url = Self.url(for: track, points: points) else { return nil }
        return await image(at: url)
    }

    public func image(at url: URL) async -> NSImage? {
        if let cached = images.object(forKey: url as NSURL) { return cached }
        if let task = inFlight[url] { return await task.value }
        let task = Task<NSImage?, Never> {
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
            return NSImage(data: data)
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image { images.setObject(image, forKey: url as NSURL) }
        return image
    }

    /// The most prominent usable color in the track's artwork, or nil for grey covers.
    public func accent(for track: Track) async -> NSColor? {
        guard let url = Self.url(for: track, points: 60) else { return nil }
        if let known = accents[url] { return known }
        guard let image = await image(at: url) else { return nil }
        let color = await Task.detached(priority: .utility) { ArtworkPalette.dominantColor(in: image) }.value
        accents[url] = color
        return color
    }

    /// The accent color for a playlist or album cover.
    public func accent(for thumbnails: [Thumbnail]) async -> NSColor? {
        guard let thumb = thumbnails.best(atLeast: 120) ?? thumbnails.last else { return nil }
        let url = thumb.resized(to: 120)
        if let known = accents[url] { return known }
        guard let image = await image(at: url) else { return nil }
        let color = await Task.detached(priority: .utility) { ArtworkPalette.dominantColor(in: image) }.value
        accents[url] = color
        return color
    }

    static func url(for track: Track, points: CGFloat) -> URL? {
        guard let thumb = track.thumbnails.best(atLeast: Int(points * 2)) ?? track.thumbnails.last else { return nil }
        return thumb.resized(to: Int(points * 2))
    }
}
