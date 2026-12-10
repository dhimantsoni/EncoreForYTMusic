//
//  ShortcutSettings.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import AppKit
import SwiftUI

/// Settings → Shortcuts: every action with its shortcut in Encore and, optionally, one
/// that works while you're in another app. Click a shortcut, then press the new keys.
struct ShortcutSettings: View {
    let shortcuts: ShortcutStore
    /// "<action>-app" or "<action>-global" while recording.
    @State private var recording: String?
    @State private var note: String?

    var body: some View {
        Form {
            Section {
                Text("Click a shortcut, then press the new keys. Delete clears it; Esc cancels. \u{201C}In other apps\u{201D} shortcuts work while you're using another app.")
                    .foregroundStyle(.secondary)
                if let note {
                    Text(note).foregroundStyle(.orange)
                }
            }
            ForEach(ShortcutAction.groups, id: \.0) { group in
                Section {
                    ForEach(group.1, id: \.self) { action in
                        LabeledContent(action.title) {
                            HStack(spacing: 12) {
                                recorder(action, global: false)
                                recorder(action, global: true)
                            }
                        }
                    }
                } header: {
                    // Column headings over the two shortcut columns.
                    HStack(spacing: 12) {
                        Text(group.0)
                        Spacer()
                        Text("In Encore").frame(width: 96)
                        Text("In other apps").frame(width: 96)
                    }
                }
            }
            Section {
                HStack {
                    Spacer()
                    Button("Restore defaults") {
                        shortcuts.restoreDefaults()
                        note = nil
                    }
                    .disabled(!shortcuts.hasChanges)
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .onDisappear { stop() }
    }

    private func recorder(_ action: ShortcutAction, global: Bool) -> some View {
        let id = "\(action.rawValue)-\(global ? "global" : "app")"
        let current = global ? shortcuts.global(action) : shortcuts.inApp(action)
        return ShortcutRecorder(text: recording == id ? "Press keys\u{2026}" : current?.display ?? "\u{2014}",
                                isRecording: recording == id) {
            if recording == id { stop() } else { start(id, action: action, global: global) }
        }
    }

    // MARK: Recording

    @State private var monitor: Any?

    private func start(_ id: String, action: ShortcutAction, global: Bool) {
        stop()
        recording = id
        note = nil
        shortcuts.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = Int(event.keyCode)
            if code == 53 { // Esc: cancel
                stop()
            } else if (code == 51 || code == 117) && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
                // Delete clears it.
                shortcuts.isRecording = false
                shortcuts.set(nil, for: action, global: global)
                stop()
            } else if let shortcut = Shortcut(event: event) {
                if global && !shortcut.hasCommandLikeModifier {
                    note = "Shortcuts for other apps need ⌘, ⌥ or ⌃, so they don't get in the way of typing."
                } else if !global && !shortcut.hasCommandLikeModifier && !shortcut.needsNoModifier {
                    note = "Add ⌘, ⌥ or ⌃: on its own, that key is for typing."
                } else {
                    shortcuts.isRecording = false
                    if let taken = shortcuts.set(shortcut, for: action, global: global) {
                        note = "\(shortcut.display) was \(taken.title)'s shortcut; that one is now cleared."
                    }
                    stop()
                }
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        shortcuts.isRecording = false
    }
}

/// A shortcut as a small key cap; click to record a new one.
private struct ShortcutRecorder: View {
    let text: String
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(.body, design: .rounded).monospacedDigit())
                .frame(width: 84)
                .padding(.vertical, 3)
                .padding(.horizontal, 6)
                .background(RoundedRectangle(cornerRadius: 6).fill(isRecording ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.15)))
                .foregroundStyle(isRecording ? Color.accentColor : text == "\u{2014}" ? .secondary : .primary)
        }
        .buttonStyle(.plain)
        .help(isRecording ? "Press the new keys (Esc cancels)" : "Click to change")
    }
}
