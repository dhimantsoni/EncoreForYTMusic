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
        CommandGroup(before: .sidebar) { MenuItems(model: model, menu: .view) }
        CommandMenu("Song") { MenuItems(model: model, menu: .song) }
        CommandMenu("Controls") { MenuItems(model: model, menu: .controls) }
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
            .keyboardShortcut("1")
        Button("Explore") { model.sidebarSelection = .explore }
            .keyboardShortcut("2")
        Button("Radio") { model.sidebarSelection = .radio }
            .keyboardShortcut("3")
        Button("Liked music") { model.sidebarSelection = .liked }
            .keyboardShortcut("4")
        Button("Search") { model.isNowPlayingOpen = false; model.searchRequest += 1 }
            .keyboardShortcut("f")
        Button("Back") { model.goBack() }
            .keyboardShortcut("[")
            .disabled(model.history.isEmpty)
        Divider()
        Button(model.isNowPlayingOpen ? "Close now playing" : "Now playing") {
            model.isNowPlayingOpen.toggle()
        }
        .keyboardShortcut("p", modifiers: [.command, .option])
        .disabled(track == nil && !model.isNowPlayingOpen)
        Button(model.isNowPlayingOpen && model.isLyricsOpen ? "Hide lyrics" : "Lyrics") { showPanel(lyrics: true) }
            .keyboardShortcut("u", modifiers: [.command, .option])
            .disabled(track == nil)
        Button(model.isNowPlayingOpen && model.isQueueOpen ? "Hide playing next" : "Playing next") { showPanel(lyrics: false) }
            .keyboardShortcut("q", modifiers: [.command, .option])
            .disabled(track == nil)
        Divider()
    }

    @ViewBuilder private var songItems: some View {
        Button("Play next") { if let track { engine.playNext([track]) } }
            .disabled(track == nil)
        Button("Add to queue") { if let track { engine.addToQueue([track]) } }
            .disabled(track == nil)
        Button("Start radio") { if let track { Task { try? await engine.playRadio(for: track) } } }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(track == nil)
        Divider()
        Button("Go to album") { if let id = track?.album?.id { go(to: .album(id)) } }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(track?.album?.id == nil)
        Button("Go to artist") { if let id = artistId { go(to: .artist(id)) } }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(artistId == nil)
        Divider()
        // Liking needs a YouTube call YTMusicKit doesn't have yet.
        Button("Like") {}
            .keyboardShortcut("l")
            .disabled(true)
    }

    @ViewBuilder private var controlItems: some View {
        Button(engine.isPlaying ? "Pause" : "Play") { typingOr(#selector(NSResponder.insertText(_:)), " ") { engine.togglePlayPause() } }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(track == nil)
        Button("Stop") { engine.stop() }
            .keyboardShortcut(".")
            .disabled(track == nil)
        Button("Next") { typingOr(#selector(NSResponder.moveToEndOfLine(_:))) { engine.next() } }
            .keyboardShortcut(.rightArrow)
            .disabled(!engine.hasNext)
        Button("Previous") { typingOr(#selector(NSResponder.moveToBeginningOfLine(_:))) { engine.previous() } }
            .keyboardShortcut(.leftArrow)
            .disabled(track == nil)
        Button("Go to current song") { goToCurrentSong() }
            .keyboardShortcut("l", modifiers: [.command, .option])
            .disabled(track == nil)
        Divider()
        Button("Increase volume") { typingOr(#selector(NSResponder.moveToBeginningOfDocument(_:))) { engine.volume = min(1, engine.volume + 0.1) } }
            .keyboardShortcut(.upArrow)
        Button("Decrease volume") { typingOr(#selector(NSResponder.moveToEndOfDocument(_:))) { engine.volume = max(0, engine.volume - 0.1) } }
            .keyboardShortcut(.downArrow)
        Divider()
        Toggle("Shuffle", isOn: Binding(get: { engine.isShuffled }, set: { engine.setShuffle($0) }))
            .keyboardShortcut("s")
        Picker("Repeat", selection: Binding(get: { engine.repeatMode }, set: { engine.repeatMode = $0 })) {
            Text("Off").tag(RepeatMode.off)
            Text("All").tag(RepeatMode.all)
            Text("One").tag(RepeatMode.one)
        }
        Button("Change repeat") { engine.repeatMode = engine.repeatMode.next }
            .keyboardShortcut("r")
        Toggle("Autoplay", isOn: Binding(get: { engine.autoplay }, set: { engine.autoplay = $0 }))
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

    /// Lyrics and Playing next open in the now-playing view; choosing the open one closes it.
    private func showPanel(lyrics: Bool) {
        let isOpen = model.isNowPlayingOpen && (lyrics ? model.isLyricsOpen : model.isQueueOpen)
        if isOpen {
            if lyrics { model.isLyricsOpen = false } else { model.isQueueOpen = false }
        } else {
            model.isNowPlayingOpen = true
            model.isLyricsOpen = lyrics
            model.isQueueOpen = !lyrics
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
