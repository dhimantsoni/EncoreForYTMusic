//
//  LyricsStore.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI
import YTMusicKit

/// Fetches and keeps each song's lyrics, including "this song has none": YouTube Music's, or
/// Better Lyrics' word-by-word ones first when that option is on.
@Observable
final class LyricsStore {
    enum Status { case loading, none, failed, timed(TimedLyrics), plain(text: String, source: String?) }

    private let ytmusic: YTMusic
    private var cache: [String: Status] = [:]
    private(set) var isWordByWord = false

    init(ytmusic: YTMusic) { self.ytmusic = ytmusic }

    func setWordByWord(_ isOn: Bool) {
        guard isOn != isWordByWord else { return }
        isWordByWord = isOn
        cache = [:]
    }

    func status(of track: Track) -> Status { cache[track.videoId] ?? .loading }

    /// `duration` is the player's, for songs that don't list their length.
    func load(_ track: Track, duration: TimeInterval?) async {
        let id = track.videoId
        switch status(of: track) {
        case .timed, .plain, .none: return
        default: cache[id] = .loading
        }
        let words = isWordByWord
        let queue = try? await ytmusic.watchQueue(videoId: id)
        // Search results don't list a song's length, and Better Lyrics matches by it.
        let length = track.duration ?? queue?.tracks.first { $0.videoId == id }?.duration ?? duration
        if words, let length, length > 0, let found = try? await BetterLyrics.lyrics(for: track, duration: length, key: nil) {
            if words == isWordByWord { cache[id] = .timed(found) }
            return
        }
        let result: Status
        do {
            if let queue {
                if let browseId = queue.lyricsBrowseId, let lyrics = try await ytmusic.lyrics(browseId: browseId) {
                    result = lyrics.isTimed
                        ? .timed(TimedLyrics(lines: lyrics.lines.map { .init(text: $0.text, start: $0.start, end: $0.end) }, source: lyrics.source))
                        : .plain(text: lyrics.text, source: lyrics.source)
                } else {
                    result = .none
                }
            } else {
                result = .failed
            }
        } catch {
            result = .failed
        }
        if words == isWordByWord { cache[id] = result }
    }
}
