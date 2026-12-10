//
//  SpaceToPlay.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/6/26.
//

import AppKit

/// Space plays and pauses wherever you are in Encore's window, as in Apple Music, unless
/// you're typing. The Controls menu's Space shortcut alone isn't enough: lists (the
/// sidebar, song lists) take Space for jumping to an item before the menu sees it.
@MainActor
enum SpaceToPlay {
    private static var monitor: Any?

    /// `isOn` says whether Space is still Play / Pause (Settings → Shortcuts can change it).
    static func install(isOn: @escaping @MainActor () -> Bool, _ toggle: @escaping @MainActor () -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 49, // Space
                  MainActor.assumeIsolated(isOn),
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  let window = event.window, window.isKeyWindow, isMainWindow(window) else { return event }
            // Typing: the search field and the playlist sheet's fields get their space.
            if let editor = window.firstResponder as? NSTextView, editor.isEditable { return event }
            if !event.isARepeat { toggle() }
            return nil
        }
    }

    /// Encore's own window, not Settings, a sheet or a popover.
    private static func isMainWindow(_ window: NSWindow) -> Bool {
        guard window.attachedSheet == nil, !(window is NSPanel), window.canBecomeMain else { return false }
        let names = [window.identifier?.rawValue ?? "", window.frameAutosaveName]
        return !names.contains { $0.localizedCaseInsensitiveContains("settings") }
    }
}
