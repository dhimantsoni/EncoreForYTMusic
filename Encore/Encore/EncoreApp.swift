//
//  EncoreApp.swift
//  Encore
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppIntents
import SwiftUI
import YTMusicUI

@main
struct EncoreApp: App {
    @State private var model = AppModel()
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    init() {
        // Lets Siri know the profile and playlist names its phrases can use.
        EncoreShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView(model: model)
        }
        .defaultSize(width: 1180, height: 760)
        .commands { AppCommands(model: model) }

        // Window → Mini player (⇧⌘M).
        Window("Mini player", id: "mini") {
            MiniPlayerView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowLevel(model.settings.miniPlayerOnTop ? .floating : .normal)
        .defaultPosition(.topTrailing)
        .restorationBehavior(.disabled)

        Settings {
            SettingsView(model: model)
        }
    }
}

/// Settings → General → When you close the window: quit Encore, or keep the music playing
/// (the standard; clicking Encore in the Dock brings the window back).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { AppModel.current?.settings.quitsOnClose ?? false }
    }
}
