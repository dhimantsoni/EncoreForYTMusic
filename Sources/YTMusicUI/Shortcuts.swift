//
//  Shortcuts.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Something a keyboard shortcut can do (Settings → Shortcuts).
public enum ShortcutAction: String, CaseIterable, Sendable {
    case playPause, next, previous, stop, volumeUp, volumeDown, shuffle, changeRepeat
    case like, dislike, startRadio, goToAlbum, goToArtist, goToCurrentSong
    case nowPlaying, lyrics, playingNext, miniPlayer, karaoke
    case home, explore, liked, history, search, back

    var title: String {
        switch self {
        case .playPause: "Play / Pause"
        case .next: "Next song"
        case .previous: "Previous song"
        case .stop: "Stop"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .shuffle: "Shuffle"
        case .changeRepeat: "Change repeat"
        case .like: "Like song"
        case .dislike: "Dislike song"
        case .startRadio: "Start radio"
        case .goToAlbum: "Go to album"
        case .goToArtist: "Go to artist"
        case .goToCurrentSong: "Go to current song"
        case .nowPlaying: "Now playing"
        case .lyrics: "Lyrics"
        case .playingNext: "Playing next"
        case .miniPlayer: "Mini player"
        case .karaoke: "Karaoke"
        case .home: "Home"
        case .explore: "Explore"
        case .liked: "Liked music"
        case .history: "History"
        case .search: "Search"
        case .back: "Back"
        }
    }

    /// Groups for the Settings list.
    static let groups: [(String, [ShortcutAction])] = [
        ("Playback", [.playPause, .next, .previous, .stop, .volumeUp, .volumeDown, .shuffle, .changeRepeat]),
        ("Song", [.like, .dislike, .startRadio, .goToAlbum, .goToArtist, .goToCurrentSong]),
        ("Windows and panels", [.nowPlaying, .lyrics, .playingNext, .miniPlayer, .karaoke]),
        ("Pages", [.home, .explore, .liked, .history, .search, .back]),
    ]

    /// Encore's own shortcuts, as the menus had them.
    var standardInApp: Shortcut? {
        switch self {
        case .playPause: Shortcut(key: "space", keyCode: kVK_Space, modifiers: [])
        case .next: Shortcut(key: "right", keyCode: kVK_RightArrow, modifiers: [.command])
        case .previous: Shortcut(key: "left", keyCode: kVK_LeftArrow, modifiers: [.command])
        case .stop: Shortcut(key: ".", keyCode: kVK_ANSI_Period, modifiers: [.command])
        case .volumeUp: Shortcut(key: "up", keyCode: kVK_UpArrow, modifiers: [.command])
        case .volumeDown: Shortcut(key: "down", keyCode: kVK_DownArrow, modifiers: [.command])
        case .shuffle: Shortcut(key: "s", keyCode: kVK_ANSI_S, modifiers: [.command])
        case .changeRepeat: Shortcut(key: "r", keyCode: kVK_ANSI_R, modifiers: [.command])
        case .like: Shortcut(key: "l", keyCode: kVK_ANSI_L, modifiers: [.command])
        case .dislike: nil
        case .startRadio: Shortcut(key: "r", keyCode: kVK_ANSI_R, modifiers: [.command, .option])
        case .goToAlbum: Shortcut(key: "a", keyCode: kVK_ANSI_A, modifiers: [.command, .shift])
        case .goToArtist: Shortcut(key: "r", keyCode: kVK_ANSI_R, modifiers: [.command, .shift])
        case .goToCurrentSong: Shortcut(key: "l", keyCode: kVK_ANSI_L, modifiers: [.command, .option])
        case .nowPlaying: Shortcut(key: "p", keyCode: kVK_ANSI_P, modifiers: [.command, .option])
        case .lyrics: Shortcut(key: "u", keyCode: kVK_ANSI_U, modifiers: [.command, .option])
        case .playingNext: Shortcut(key: "q", keyCode: kVK_ANSI_Q, modifiers: [.command, .option])
        case .miniPlayer: Shortcut(key: "m", keyCode: kVK_ANSI_M, modifiers: [.command, .shift])
        case .karaoke: Shortcut(key: "k", keyCode: kVK_ANSI_K, modifiers: [.command])
        case .home: Shortcut(key: "1", keyCode: kVK_ANSI_1, modifiers: [.command])
        case .explore: Shortcut(key: "2", keyCode: kVK_ANSI_2, modifiers: [.command])
        case .liked: Shortcut(key: "3", keyCode: kVK_ANSI_3, modifiers: [.command])
        case .history: Shortcut(key: "y", keyCode: kVK_ANSI_Y, modifiers: [.command])
        case .search: Shortcut(key: "f", keyCode: kVK_ANSI_F, modifiers: [.command])
        case .back: Shortcut(key: "[", keyCode: kVK_ANSI_LeftBracket, modifiers: [.command])
        }
    }

    /// Shortcuts that work in other apps, out of the box: just the transport.
    var standardGlobal: Shortcut? {
        switch self {
        case .playPause: Shortcut(key: "space", keyCode: kVK_Space, modifiers: [.control, .option])
        case .next: Shortcut(key: "right", keyCode: kVK_RightArrow, modifiers: [.control, .option])
        case .previous: Shortcut(key: "left", keyCode: kVK_LeftArrow, modifiers: [.control, .option])
        default: nil
        }
    }
}

/// A key and its modifiers, saved as the key's name, its hardware code (for shortcuts
/// in other apps) and the modifiers.
public struct Shortcut: Codable, Hashable, Sendable {
    /// A character ("l", "1", "[") or a named key ("space", "left", "f5", …).
    var key: String
    var keyCode: Int
    var modifierBits: UInt

    init(key: String, keyCode: Int, modifiers: NSEvent.ModifierFlags) {
        self.key = key
        self.keyCode = keyCode
        modifierBits = modifiers.intersection([.command, .option, .control, .shift]).rawValue
    }

    var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifierBits) }

    private static let named: [Int: (name: String, symbol: String)] = [
        kVK_Space: ("space", "Space"), kVK_LeftArrow: ("left", "←"), kVK_RightArrow: ("right", "→"),
        kVK_UpArrow: ("up", "↑"), kVK_DownArrow: ("down", "↓"), kVK_Return: ("return", "↩"),
        kVK_Tab: ("tab", "⇥"), kVK_Delete: ("delete", "⌫"), kVK_ForwardDelete: ("forwardDelete", "⌦"),
        kVK_Home: ("home", "↖"), kVK_End: ("end", "↘"), kVK_PageUp: ("pageUp", "⇞"), kVK_PageDown: ("pageDown", "⇟"),
        kVK_F1: ("f1", "F1"), kVK_F2: ("f2", "F2"), kVK_F3: ("f3", "F3"), kVK_F4: ("f4", "F4"),
        kVK_F5: ("f5", "F5"), kVK_F6: ("f6", "F6"), kVK_F7: ("f7", "F7"), kVK_F8: ("f8", "F8"),
        kVK_F9: ("f9", "F9"), kVK_F10: ("f10", "F10"), kVK_F11: ("f11", "F11"), kVK_F12: ("f12", "F12"),
    ]

    /// From a key press while recording; nil for a modifier on its own or Escape.
    init?(event: NSEvent) {
        let code = Int(event.keyCode)
        if code == kVK_Escape { return nil }
        if let named = Self.named[code] {
            key = named.name
        } else if let chars = event.charactersIgnoringModifiers?.lowercased(), let c = chars.first, !chars.isEmpty {
            key = String(c)
        } else {
            return nil
        }
        keyCode = code
        modifierBits = event.modifierFlags.intersection([.command, .option, .control, .shift]).rawValue
    }

    /// Function keys, arrows and Space may stand alone in Encore; anything else needs a modifier.
    var needsNoModifier: Bool { key == "space" || ["left", "right", "up", "down"].contains(key) || key.hasPrefix("f") && key.count > 1 }

    var hasCommandLikeModifier: Bool { !modifiers.intersection([.command, .option, .control]).isEmpty }

    /// As menus show it: ⌃⌥⇧⌘ then the key.
    var display: String {
        var s = ""
        if modifiers.contains(.control) { s += "⌃" }
        if modifiers.contains(.option) { s += "⌥" }
        if modifiers.contains(.shift) { s += "⇧" }
        if modifiers.contains(.command) { s += "⌘" }
        let symbol = Self.named.values.first { $0.name == key }?.symbol ?? key.uppercased()
        return s + symbol
    }

    /// For SwiftUI menus.
    var keyboardShortcut: KeyboardShortcut {
        let equivalent: KeyEquivalent = switch key {
        case "space": .space
        case "left": .leftArrow
        case "right": .rightArrow
        case "up": .upArrow
        case "down": .downArrow
        case "return": .return
        case "tab": .tab
        case "delete": .delete
        case "forwardDelete": .deleteForward
        case "home": .home
        case "end": .end
        case "pageUp": .pageUp
        case "pageDown": .pageDown
        default:
            if key.count > 1, key.hasPrefix("f"), let n = Int(key.dropFirst()), let scalar = UnicodeScalar(0xF703 + n) {
                KeyEquivalent(Character(scalar))
            } else {
                KeyEquivalent(Character(key))
            }
        }
        var m: SwiftUI.EventModifiers = []
        if modifiers.contains(.command) { m.insert(.command) }
        if modifiers.contains(.option) { m.insert(.option) }
        if modifiers.contains(.control) { m.insert(.control) }
        if modifiers.contains(.shift) { m.insert(.shift) }
        return KeyboardShortcut(equivalent, modifiers: m)
    }

    /// Carbon's modifier bits, for shortcuts in other apps.
    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if modifiers.contains(.command) { m |= UInt32(cmdKey) }
        if modifiers.contains(.option) { m |= UInt32(optionKey) }
        if modifiers.contains(.control) { m |= UInt32(controlKey) }
        if modifiers.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }
}

/// Your shortcuts: Encore's own (in the menus) and ones that work in other apps. Only
/// changes from the standard ones are saved; a cleared shortcut is saved as cleared.
@MainActor @Observable
public final class ShortcutStore {
    private static let inAppKey = "shortcuts", globalKey = "globalShortcuts"
    /// nil value: cleared on purpose. Missing key: the standard one.
    private var inAppChanges: [String: Shortcut?]
    private var globalChanges: [String: Shortcut?]
    /// Set while a shortcut is being recorded, so the old ones don't fire.
    var isRecording = false { didSet { onGlobalChange?() } }
    @ObservationIgnored var onGlobalChange: (() -> Void)?

    init() {
        inAppChanges = Self.load(Self.inAppKey)
        globalChanges = Self.load(Self.globalKey)
    }

    func inApp(_ action: ShortcutAction) -> Shortcut? {
        if let change = inAppChanges[action.rawValue] { return change }
        return action.standardInApp
    }

    func global(_ action: ShortcutAction) -> Shortcut? {
        if let change = globalChanges[action.rawValue] { return change }
        return action.standardGlobal
    }

    /// The menu shortcut for `action` (nil when cleared).
    func menu(_ action: ShortcutAction) -> KeyboardShortcut? { isRecording ? nil : inApp(action)?.keyboardShortcut }

    /// Sets one, taking the same keys away from any other action in that list.
    /// Returns the action that lost them, if any.
    @discardableResult
    func set(_ shortcut: Shortcut?, for action: ShortcutAction, global isGlobal: Bool) -> ShortcutAction? {
        var taken: ShortcutAction?
        if let shortcut {
            for other in ShortcutAction.allCases where other != action {
                if (isGlobal ? global(other) : inApp(other)) == shortcut {
                    taken = other
                    write(nil, for: other, global: isGlobal)
                }
            }
        }
        write(shortcut, for: action, global: isGlobal)
        return taken
    }

    private func write(_ shortcut: Shortcut?, for action: ShortcutAction, global isGlobal: Bool) {
        let standard = isGlobal ? action.standardGlobal : action.standardInApp
        if isGlobal {
            if shortcut == standard { globalChanges[action.rawValue] = nil } else { globalChanges[action.rawValue] = .some(shortcut) }
            Self.save(globalChanges, Self.globalKey)
            onGlobalChange?()
        } else {
            if shortcut == standard { inAppChanges[action.rawValue] = nil } else { inAppChanges[action.rawValue] = .some(shortcut) }
            Self.save(inAppChanges, Self.inAppKey)
        }
    }

    func restoreDefaults() {
        inAppChanges = [:]
        globalChanges = [:]
        UserDefaults.standard.removeObject(forKey: Self.inAppKey)
        UserDefaults.standard.removeObject(forKey: Self.globalKey)
        onGlobalChange?()
    }

    var hasChanges: Bool { !inAppChanges.isEmpty || !globalChanges.isEmpty }

    /// Every action with a shortcut in other apps.
    var globalShortcuts: [(ShortcutAction, Shortcut)] {
        isRecording ? [] : ShortcutAction.allCases.compactMap { a in global(a).map { (a, $0) } }
    }

    private struct Entry: Codable { var shortcut: Shortcut? }

    private static func load(_ key: String) -> [String: Shortcut?] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return entries.mapValues(\.shortcut)
    }

    private static func save(_ changes: [String: Shortcut?], _ key: String) {
        let entries = changes.mapValues { Entry(shortcut: $0) }
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: key)
    }
}

/// Registers the shortcuts that work in other apps with macOS (no permission needed)
/// and runs their actions when pressed.
@MainActor
final class GlobalHotKeys {
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: ShortcutAction] = [:]
    private var handler: EventHandlerRef?
    private let perform: (ShortcutAction) -> Void

    init(perform: @escaping (ShortcutAction) -> Void) {
        self.perform = perform
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard let context else { return noErr }
            let keys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { keys.pressed(id.id) }
            return noErr
        }, 1, &spec, me, &handler)
    }

    func register(_ shortcuts: [(ShortcutAction, Shortcut)]) {
        for ref in refs { UnregisterEventHotKey(ref) }
        refs = []
        actions = [:]
        for (i, (action, shortcut)) in shortcuts.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x454E4352), id: UInt32(i + 1)) // "ENCR"
            if RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, id,
                                   GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
                actions[UInt32(i + 1)] = action
            }
        }
    }

    private func pressed(_ id: UInt32) {
        if let action = actions[id] { perform(action) }
    }
}
