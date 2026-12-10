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
        CommandGroup(before: .windowList) { MiniPlayerMenuItem() }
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
            .keyboardShortcut("1")
        Button("Explore") { model.sidebarSelection = .explore }
            .keyboardShortcut("2")
        Button("Liked music") { model.sidebarSelection = .liked }
            .keyboardShortcut("3")
        Button("History") { model.sidebarSelection = .history }
            .keyboardShortcut("y")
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
        Button(model.isLyricsOpen ? "Hide lyrics" : "Lyrics") { model.togglePanel(lyrics: true) }
            .keyboardShortcut("u", modifiers: [.command, .option])
        Button(model.isQueueOpen ? "Hide playing next" : "Playing next") { model.togglePanel(lyrics: false) }
            .keyboardShortcut("q", modifiers: [.command, .option])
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
        Button(track.map(model.edits.isLiked) == true ? "Unlike" : "Like") { if let track { model.edits.toggleLike(track) } }
            .keyboardShortcut("l")
            .disabled(track == nil || !model.isSignedIn)
        Button(track.map(model.edits.isDisliked) == true ? "Undo dislike" : "Dislike") { if let track { model.toggleDislike(track) } }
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
        Button("Increase volume") { typingOr(#selector(NSResponder.moveToBeginningOfDocument(_:))) { let v = VolumeControl(engine: engine); v.value = min(1, v.value + Float(model.settings.volumeStep)) } }
            .keyboardShortcut(.upArrow)
        Button("Decrease volume") { typingOr(#selector(NSResponder.moveToEndOfDocument(_:))) { let v = VolumeControl(engine: engine); v.value = max(0, v.value - Float(model.settings.volumeStep)) } }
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
        Toggle("Autoplay", isOn: Binding(get: { model.settings.autoplay }, set: { model.settings.autoplay = $0 }))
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
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Mini player") { openWindow(id: "mini") }
            .keyboardShortcut("m", modifiers: [.command, .shift])
        Divider()
    }
}
