//
//  LyricsLook.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import SwiftUI

/// How lyrics are drawn (Settings → Playback → Lyrics), passed down from the window.
struct LyricsLook: Equatable {
    /// Times the standard size (26 in Now playing, 22 in the side panel).
    var scale: CGFloat = 1
    var alignment: LyricsAlignment = .left
    var highlight: LyricsHighlight = .white
    var extra: LyricsExtra = .none
    /// Blur on lines that aren't being sung.
    var blur: CGFloat = 2.5
}

extension EnvironmentValues {
    @Entry var lyricsLook = LyricsLook()
    /// The colour of the line being sung (white unless Settings says otherwise).
    @Entry var lyricsHighlightColor: Color = .white
}

extension AppSettings {
    var lyricsLook: LyricsLook {
        LyricsLook(scale: lyricsSize(standard: 100) / 100, alignment: lyricsAlignment,
                   highlight: lyricsHighlight, extra: lyricsExtra, blur: lyricsBlurRadius)
    }
}
