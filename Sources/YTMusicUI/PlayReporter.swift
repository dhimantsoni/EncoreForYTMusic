//
//  PlayReporter.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/6/26.
//

import Foundation
import PlayerKit
import YTMusicKit

/// Tells YouTube about the songs you play in Encore, so they go into your YouTube Music
/// history and count toward Home, Quick picks and your mixes (DESIGN.md → History).
/// A song is reported once it has played for `threshold` seconds, so songs skipped
/// straight away aren't. Signed in only, and only while the setting is on.
@MainActor
final class PlayReporter {
    /// Seconds of a song that must play before it's reported.
    static let threshold: TimeInterval = 10

    private let engine: PlayerEngine
    private let ytmusic: YTMusic
    private let isOn: () -> Bool
    private var waiting: Task<Void, Never>?

    init(engine: PlayerEngine, ytmusic: YTMusic, isOn: @escaping () -> Bool) {
        self.engine = engine
        self.ytmusic = ytmusic
        self.isOn = isOn
    }

    /// Call when a song starts; the previous one stops waiting.
    func songStarted(_ track: Track?) {
        waiting?.cancel()
        guard let track else { return }
        waiting = Task { [weak self] in
            // Polls once a second: playing time, not wall time (pauses don't count).
            while !Task.isCancelled {
                guard let self, self.engine.currentTrack?.videoId == track.videoId else { return }
                if self.engine.currentTime >= Self.threshold { break }
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled, let self, self.isOn(), self.ytmusic.isAuthenticated else { return }
            do {
                try await self.ytmusic.addToHistory(videoId: track.videoId)
            } catch {
                // Not worth interrupting the music for; the next song tries again.
                print("Encore: couldn't add \(track.videoId) to YouTube history: \(error)")
            }
        }
    }
}
