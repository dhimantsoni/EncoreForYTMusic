//
//  PlaybackBehaviour.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import AppKit
import PlayerKit
import UserNotifications
import YTMusicKit

/// Settings that act on each song change: skipping disliked songs, the song-change
/// notification, and remembering the queue so the next launch can resume it.
@MainActor
final class PlaybackBehaviour: NSObject, UNUserNotificationCenterDelegate {
    private let engine: PlayerEngine
    private let settings: AppSettings
    private let edits: LibraryEdits
    /// The song the listener chose themselves (never skipped for being disliked).
    var chosen: String?
    /// True while the saved queue is being brought back (no notification for it).
    private var restoring = false
    private var saveTimer: Timer?

    private static let savedKey = "resumeQueue"

    init(engine: PlayerEngine, settings: AppSettings, edits: LibraryEdits) {
        self.engine = engine
        self.settings = settings
        self.edits = edits
        super.init()
        UNUserNotificationCenter.current().delegate = self
        // Saves the position now and then, and on quit, so a crash loses little.
        saveTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    func songChanged(_ track: Track?) {
        guard let track else { return }
        // A song started on its own (a radio's first song) counts as chosen too.
        let isChosen = track.videoId == chosen || engine.queue.count == 1
        if settings.skipsDisliked, !isChosen, edits.isDisliked(track), engine.hasNext {
            engine.next()
            return
        }
        if !restoring { notify(track) }
        save()
    }

    // MARK: Resume

    private struct Saved: Codable {
        var tracks: [Track]
        var index: Int
        var position: TimeInterval
        var source: String?
    }

    /// The listener's queue (not autoplay's suggestions), the song and where in it.
    func save() {
        guard settings.resumesAtLaunch, let index = engine.currentIndex else { return }
        let own = engine.queue.enumerated().filter { $0.offset <= index || !$0.element.isAutoplay }
        guard let at = own.firstIndex(where: { $0.offset == index }) else { return }
        let saved = Saved(tracks: own.map(\.element.track), index: at, position: engine.currentTime, source: engine.source)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.savedKey)
    }

    /// Loads the saved queue paused where it was, if Settings says to.
    func restore() {
        guard settings.resumesAtLaunch,
              let data = UserDefaults.standard.data(forKey: Self.savedKey),
              let saved = try? JSONDecoder().decode(Saved.self, from: data),
              saved.tracks.indices.contains(saved.index) else { return }
        restoring = true
        chosen = saved.tracks[saved.index].videoId
        engine.load(saved.tracks, startAt: saved.index, position: saved.position, source: saved.source)
        restoring = false
    }

    // MARK: Notification

    private func notify(_ track: Track) {
        guard settings.notifiesOnSongChange, !(settings.notifiesOnlyInBackground && NSApp.isActive) else { return }
        let center = UNUserNotificationCenter.current()
        Task {
            guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = track.title
            content.body = [track.artistLine, track.album?.name].compactMap { $0 }.filter { !$0.isEmpty }
                .joined(separator: " · ")
            if let image = await Self.artworkFile(for: track) {
                content.attachments = [image]
            }
            // One at a time: each song replaces the last one's notification.
            center.removeAllDeliveredNotifications()
            try? await center.add(UNNotificationRequest(identifier: "song", content: content, trigger: nil))
        }
    }

    /// The song's artwork as a file, which notifications need.
    private static func artworkFile(for track: Track) async -> UNNotificationAttachment? {
        guard let url = ArtworkLoader.url(for: track, points: 120),
              let image = await ArtworkLoader.shared.image(at: url),
              let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("encore-art-\(track.videoId).png")
        guard (try? png.write(to: file)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "art", url: file)
    }

    /// Shows the banner even while Encore is in front (when Settings allows that).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions { [.banner] }
}
