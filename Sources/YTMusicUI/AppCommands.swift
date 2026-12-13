//
//  AppCommands.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// The Song, Controls and View menus (DESIGN.md → Menus). Items are greyed out when
/// they can't apply, such as Next at the end of the queue.
public struct AppCommands: Commands {
    let model: AppModel

    public init(model: AppModel) { self.model = model }

    public var body: some Commands {
        SidebarCommands()
        CommandGroup(after: .appInfo) { UpdateMenuItem(updater: model.updater) }
        CommandGroup(before: .sidebar) { MenuItems(model: model, menu: .view) }
        CommandMenu("Song") { MenuItems(model: model, menu: .song) }
        CommandMenu("Controls") { MenuItems(model: model, menu: .controls) }
        CommandGroup(before: .windowList) { MiniPlayerMenuItem(shortcuts: model.shortcuts) }
    }
}

/// Encore → Check for Updates…, greyed out while a check is running.
private struct UpdateMenuItem: View {
    let updater: AppUpdater

    var body: some View {
        Button("Check for Updates…") { updater.checkForUpdates() }
            .disabled(!updater.canCheck)
    }
}

/// The menus' items. A view, not `Commands`, so they follow the player (enabled, titles, checks).
private struct MenuItems: View {
    enum Menu { case view, song, controls }
    let model: AppModel
    let menu: Menu

    private var engine: PlayerEngine { model.engine }
    private var track: Track? { engine.currentTrack }

    var body: some View {
        switch menu {
        case .view: viewItems
        case .song: songItems
        case .controls: controlItems
        }
    }

    @ViewBuilder private var viewItems: some View {
        Button("Home") { model.sidebarSelection = .home }
            .keyboardShortcut(model.shortcuts.menu(.home))
        Button("Explore") { model.sidebarSelection = .explore }
            .keyboardShortcut(model.shortcuts.menu(.explore))
        Button("Liked music") { model.sidebarSelection = .liked }
            .keyboardShortcut(model.shortcuts.menu(.liked))
        Button("History") { model.sidebarSelection = .history }
            .keyboardShortcut(model.shortcuts.menu(.history))
        Button("Search") { model.isNowPlayingOpen = false; model.searchRequest += 1 }
            .keyboardShortcut(model.shortcuts.menu(.search))
        Button("Back") { model.goBack() }
            .keyboardShortcut(model.shortcuts.menu(.back))
            .disabled(model.history.isEmpty)
        Divider()
        Button(model.isNowPlayingOpen ? "Close now playing" : "Now playing") {
            model.isNowPlayingOpen.toggle()
        }
        .keyboardShortcut(model.shortcuts.menu(.nowPlaying))
        .disabled(track == nil && !model.isNowPlayingOpen)
        Button(model.isLyricsOpen ? "Hide lyrics" : "Lyrics") { model.togglePanel(lyrics: true) }
            .keyboardShortcut(model.shortcuts.menu(.lyrics))
        Button(model.isQueueOpen ? "Hide playing next" : "Playing next") { model.togglePanel(lyrics: false) }
            .keyboardShortcut(model.shortcuts.menu(.playingNext))
        Button(model.isKaraokeOpen ? "Leave karaoke" : "Karaoke") { model.isKaraokeOpen.toggle() }
            .keyboardShortcut(model.shortcuts.menu(.karaoke))
            .disabled(!model.hasWordLyrics && !model.isKaraokeOpen)
        Divider()
        ProfileMenu(profiles: model.profiles)
        Divider()
    }

    @ViewBuilder private var songItems: some View {
        Button("Play next") { if let track { engine.playNext([track]) } }
            .disabled(track == nil)
        Button("Add to queue") { if let track { engine.addToQueue([track]) } }
            .disabled(track == nil)
        Button("Start radio") { if let track { Task { try? await engine.playRadio(for: track) } } }
            .keyboardShortcut(model.shortcuts.menu(.startRadio))
            .disabled(track == nil)
        Divider()
        Button("Go to album") { if let id = track?.album?.id { go(to: .album(id)) } }
            .keyboardShortcut(model.shortcuts.menu(.goToAlbum))
            .disabled(track?.album?.id == nil)
        Button("Go to artist") { if let id = artistId { go(to: .artist(id)) } }
            .keyboardShortcut(model.shortcuts.menu(.goToArtist))
            .disabled(artistId == nil)
        Divider()
        Button(track.map(model.edits.isLiked) == true ? "Unlike" : "Like") { if let track { model.edits.toggleLike(track) } }
            .keyboardShortcut(model.shortcuts.menu(.like))
            .disabled(track == nil || !model.isSignedIn)
        Button(track.map(model.edits.isDisliked) == true ? "Undo dislike" : "Dislike") { if let track { model.toggleDislike(track) } }
            .keyboardShortcut(model.shortcuts.menu(.dislike))
            .disabled(track == nil || !model.isSignedIn)
        SwiftUI.Menu("Add to playlist") {
            Button("New playlist…") { if let track { model.playlistSheet = .new([track]) } }
            if !model.edits.choices.isEmpty { Divider() }
            ForEach(model.edits.choices) { choice in
                Button(choice.title) { if let track { model.edits.add([track], to: choice) } }
            }
        }
        .disabled(track == nil || !model.isSignedIn)
        // The selected songs on your playlist or History (not the playing song).
        Button(model.removeSelection?.label ?? "Remove from playlist") {
            typingOr(#selector(NSResponder.deleteBackward(_:))) { model.removeSelection?.action() }
        }
        .keyboardShortcut(.delete, modifiers: [])
        .disabled(model.removeSelection == nil)
    }

    @ViewBuilder private var controlItems: some View {
        Button(engine.isPlaying ? "Pause" : "Play") { typingOr(#selector(NSResponder.insertText(_:)), " ") { engine.togglePlayPause() } }
            .keyboardShortcut(model.shortcuts.menu(.playPause))
            .disabled(track == nil)
        Button("Stop") { engine.stop() }
            .keyboardShortcut(model.shortcuts.menu(.stop))
            .disabled(track == nil)
        Button("Next") { typingOr(#selector(NSResponder.moveToEndOfLine(_:))) { engine.next() } }
            .keyboardShortcut(model.shortcuts.menu(.next))
            .disabled(!engine.hasNext)
        Button("Previous") { typingOr(#selector(NSResponder.moveToBeginningOfLine(_:))) { engine.previous() } }
            .keyboardShortcut(model.shortcuts.menu(.previous))
            .disabled(track == nil)
        Button("Go to current song") { goToCurrentSong() }
            .keyboardShortcut(model.shortcuts.menu(.goToCurrentSong))
            .disabled(track == nil)
        Divider()
        Button("Increase volume") { typingOr(#selector(NSResponder.moveToBeginningOfDocument(_:))) { let v = VolumeControl(engine: engine); v.value = min(1, v.value + Float(model.settings.volumeStep)) } }
            .keyboardShortcut(model.shortcuts.menu(.volumeUp))
        Button("Decrease volume") { typingOr(#selector(NSResponder.moveToEndOfDocument(_:))) { let v = VolumeControl(engine: engine); v.value = max(0, v.value - Float(model.settings.volumeStep)) } }
            .keyboardShortcut(model.shortcuts.menu(.volumeDown))
        Divider()
        Toggle("Shuffle", isOn: Binding(get: { engine.isShuffled }, set: { engine.setShuffle($0) }))
            .keyboardShortcut(model.shortcuts.menu(.shuffle))
        Picker("Repeat", selection: Binding(get: { engine.repeatMode }, set: { engine.repeatMode = $0 })) {
            Text("Off").tag(RepeatMode.off)
            Text("All").tag(RepeatMode.all)
            Text("One").tag(RepeatMode.one)
        }
        Button("Change repeat") { engine.repeatMode = engine.repeatMode.next }
            .keyboardShortcut(model.shortcuts.menu(.changeRepeat))
        Toggle("Autoplay", isOn: Binding(get: { model.settings.autoplay }, set: { model.settings.autoplay = $0 }))
        Divider()
        SleepTimerMenu(timer: model.sleepTimer)
    }

    private var artistId: String? { track?.artists.first(where: { $0.id != nil })?.id }

    /// Opens a page, closing the now-playing view so it shows.
    private func go(to item: SidebarItem) {
        model.isNowPlayingOpen = false
        model.open(item)
    }

    /// The page the song is playing from, or the now-playing view when that isn't known.
    private func goToCurrentSong() {
        if let page = model.playingFromPage {
            go(to: page)
        } else {
            model.isNowPlayingOpen = true
        }
    }

    /// Space and ⌘ arrows keep their text meaning while typing (in the search field).
    private func typingOr(_ selector: Selector, _ text: String? = nil, action: () -> Void) {
        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isEditable {
            if let text { editor.insertText(text, replacementRange: editor.selectedRange()) } else { editor.doCommand(by: selector) }
        } else {
            action()
        }
    }
}

extension RepeatMode {
    /// Off → All → One → Off, like the capsule's button.
    var next: RepeatMode {
        switch self {
        case .off: .all
        case .all: .one
        case .one: .off
        }
    }
}

/// Window → Mini player.
private struct MiniPlayerMenuItem: View {
    let shortcuts: ShortcutStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Mini player") { openWindow(id: "mini") }
            .keyboardShortcut(shortcuts.menu(.miniPlayer))
        Divider()
    }
}
