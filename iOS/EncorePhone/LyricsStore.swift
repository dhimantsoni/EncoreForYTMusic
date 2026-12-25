//
//  LyricsStore.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI
import YTMusicKit

/// Fetches and keeps each song's lyrics from YouTube Music, including "this song has none".
@Observable
final class LyricsStore {
    enum Status { case loading, none, failed, found(Lyrics) }

    private let ytmusic: YTMusic
    private var cache: [String: Status] = [:]

    init(ytmusic: YTMusic) { self.ytmusic = ytmusic }

    func status(of track: Track) -> Status { cache[track.videoId] ?? .loading }

    func load(_ track: Track) async {
        switch status(of: track) {
        case .found, .none: return
        default: cache[track.videoId] = .loading
        }
        do {
            let id = try await ytmusic.watchQueue(videoId: track.videoId).lyricsBrowseId
            let lyrics = if let id { try await ytmusic.lyrics(browseId: id) } else { nil as Lyrics? }
            cache[track.videoId] = lyrics.map(Status.found) ?? Status.none
        } catch {
            cache[track.videoId] = .failed
        }
    }
}
