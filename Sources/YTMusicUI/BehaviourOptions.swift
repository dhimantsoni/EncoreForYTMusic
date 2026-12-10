//
//  BehaviourOptions.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import Foundation
import YTMusicKit

/// What double-clicking a song in a list does (Settings → Playback).
public enum DoubleClickAction: String, CaseIterable, Sendable {
    /// Plays the list from that song on.
    case list
    /// Plays only that song (then autoplay, if it's on).
    case song
}

/// How the mini player window is laid out.
public enum MiniPlayerStyle: String, CaseIterable, Sendable {
    /// Wide and short: small artwork beside the song.
    case compact
    /// Tall: large artwork above the song.
    case artwork
}

/// The mini player's optional buttons (previous, play and next always show).
public enum MiniPlayerButton: String, CaseIterable, Sendable {
    case shuffle, repeatMode, like, volume, lyrics, queue, airplay, more, pin, openMain

    var title: String {
        switch self {
        case .shuffle: "Shuffle"
        case .repeatMode: "Repeat"
        case .like: "Like"
        case .lyrics: "Lyrics button"
        case .volume: "Volume slider"
        case .airplay: "AirPlay"
        case .queue: "Playing next list"
        case .more: "More (⋯) menu"
        case .pin: "Stay on top pin"
        case .openMain: "Open main window"
        }
    }

    static let standard: Set<MiniPlayerButton> = [.shuffle, .repeatMode, .like, .volume, .lyrics, .queue, .airplay, .more, .pin, .openMain]
}

/// Lyrics in the mini player.
public enum MiniPlayerLyrics: String, CaseIterable, Sendable {
    case off
    /// The line being sung, with the next one under it.
    case line
    /// The whole synced lyrics, scrolling, under the controls.
    case scrolling

    var title: String {
        switch self {
        case .off: "Off"
        case .line: "Current line"
        case .scrolling: "Scrolling lyrics"
        }
    }
}

extension Track {
    /// A music video (official or uploaded), as opposed to a song.
    var isMusicVideo: Bool {
        guard let type = musicVideoType else { return false }
        return type.hasSuffix("_OMV") || type.hasSuffix("_UGC") || type.hasSuffix("_OFFICIAL_SOURCE_MUSIC")
    }

    var isPodcastEpisode: Bool { musicVideoType?.hasSuffix("_PODCAST_EPISODE") == true }
}
