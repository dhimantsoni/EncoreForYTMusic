//
//  PlayerBarOptions.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import SwiftUI

/// Where the player bar sits (Settings → Layout → Player bar).
public enum PlayerBarPosition: String, CaseIterable, Sendable {
    /// The capsule floating over the bottom of the page.
    case floating
    /// A full-width bar along the bottom or top of the page.
    case bottom, top
}

public enum PlayerBarSize: String, CaseIterable, Sendable {
    case small, regular, large

    /// How much the bar is scaled from its regular size.
    var scale: CGFloat {
        switch self {
        case .small: 0.86
        case .regular: 1
        case .large: 1.18
        }
    }
}

/// The progress line, or the song's waveform (made by reading the song's audio once).
public enum ProgressStyle: String, CaseIterable, Sendable {
    case line, waveform
}

/// What clicking the player bar's artwork or song title does.
public enum PlayerBarClick: String, CaseIterable, Sendable {
    case nowPlaying, album, artist, nothing

    var title: String {
        switch self {
        case .nowPlaying: "Opens Now playing"
        case .album: "Goes to the album"
        case .artist: "Goes to the artist"
        case .nothing: "Does nothing"
        }
    }
}

/// Lyrics' look (Settings → Playback → Lyrics).
public enum LyricsAlignment: String, CaseIterable, Sendable {
    case left, center
}

/// The colour of the line being sung.
public enum LyricsHighlight: String, CaseIterable, Sendable {
    case white, accent, artwork
}

/// A second, smaller line under each lyric line, made on this Mac.
public enum LyricsExtra: String, CaseIterable, Sendable {
    case none, romanization, translation
}
