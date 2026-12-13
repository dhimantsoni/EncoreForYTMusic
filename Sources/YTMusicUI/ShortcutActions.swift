//
//  ShortcutActions.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import AppKit
import PlayerKit

extension AppModel {
    /// Runs a shortcut's action when it's pressed in another app. Actions that show
    /// something (pages, panels) bring Encore to the front first.
    func perform(_ action: ShortcutAction) {
        let track = engine.currentTrack
        #if DEBUG
        print("shortcut:", action.rawValue); fflush(stdout)
        #endif
        switch action {
        case .playPause: engine.togglePlayPause()
        case .next: engine.next()
        case .previous: engine.previous()
        case .stop: engine.stop()
        case .volumeUp:
            let v = VolumeControl(engine: engine); v.value = min(1, v.value + Float(settings.volumeStep))
        case .volumeDown:
            let v = VolumeControl(engine: engine); v.value = max(0, v.value - Float(settings.volumeStep))
        case .shuffle: engine.setShuffle(!engine.isShuffled)
        case .changeRepeat: engine.repeatMode = engine.repeatMode.next
        case .like: if let track, isSignedIn { edits.toggleLike(track) }
        case .dislike: if let track, isSignedIn { toggleDislike(track) }
        case .startRadio: if let track { Task { try? await engine.playRadio(for: track) } }
        case .miniPlayer: openMiniPlayer?()
        default:
            showMainWindow?()
            switch action {
            case .goToAlbum: if let id = track?.album?.id { isNowPlayingOpen = false; open(.album(id)) }
            case .goToArtist:
                if let id = track?.artists.first(where: { $0.id != nil })?.id { isNowPlayingOpen = false; open(.artist(id)) }
            case .goToCurrentSong:
                if let page = playingFromPage { isNowPlayingOpen = false; open(page) } else if track != nil { isNowPlayingOpen = true }
            case .nowPlaying: if track != nil || isNowPlayingOpen { isNowPlayingOpen.toggle() }
            case .lyrics: togglePanel(lyrics: true)
            case .karaoke: if hasWordLyrics || isKaraokeOpen { isKaraokeOpen.toggle() }
            case .playingNext: togglePanel(lyrics: false)
            case .home: sidebarSelection = .home
            case .explore: sidebarSelection = .explore
            case .liked: sidebarSelection = .liked
            case .history: sidebarSelection = .history
            case .search: isNowPlayingOpen = false; searchRequest += 1
            case .back: goBack()
            default: break
            }
        }
    }
}
