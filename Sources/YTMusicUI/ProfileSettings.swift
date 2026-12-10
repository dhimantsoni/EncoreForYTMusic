//
//  ProfileSettings.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/11/26.
//

import AppKit
import SwiftUI

/// Settings → Profiles: pick a profile, choose what it sets, follow Focus, and move all
/// settings to another Mac.
struct ProfileSettings: View {
    let profiles: ProfileStore
    @State private var selected: UUID?
    @State private var naming: NamingMode?
    @State private var name = ""
    @State private var confirmingImport: URL?
    @State private var problem: String?

    private enum NamingMode: Identifiable {
        case new, rename(UUID)
        var id: String { if case .rename(let id) = self { id.uuidString } else { "new" } }
    }

    private var shown: Profile? { profiles.profiles.first { $0.id == (selected ?? profiles.currentID) } }

    private enum CardItem: Identifiable {
        case profile(Profile), add
        var id: String { if case .profile(let p) = self { p.id.uuidString } else { "add" } }
    }

    private var cardRows: [[CardItem]] {
        let items = profiles.profiles.map(CardItem.profile) + [.add]
        return stride(from: 0, to: items.count, by: 3).map { Array(items[$0..<min($0 + 3, items.count)]) }
    }

    @ViewBuilder private func card(_ item: CardItem) -> some View {
        switch item {
        case .profile(let p):
            ProfileCard(profile: p, isCurrent: p.id == profiles.currentID, isShown: p.id == shown?.id) {
                selected = p.id
                profiles.switchTo(p.id)
            }
            .contextMenu {
                Button("Rename…") { name = p.name; naming = .rename(p.id) }
                Button("Delete", role: .destructive) { profiles.delete(p.id); selected = nil }
                    .disabled(profiles.profiles.count < 2)
            }
        case .add:
            Button { name = ""; naming = .new } label: {
                Label("New profile", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .padding(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    var body: some View {
        Form {
            Section {
                // Three cards a row; a plain Grid sizes itself inside the fit-to-content Settings page.
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    ForEach(Array(cardRows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(row) { item in
                                card(item)
                            }
                            if row.count < 3 { ForEach(0..<(3 - row.count), id: \.self) { _ in Color.clear.frame(height: 1) } }
                        }
                    }
                }
                .padding(.vertical, 4)
                Text("Click a profile to switch to it. Changes you make are kept in the profile you're using. Also in View → Profile (⌃⌘1–9).")
                    .font(.callout).foregroundStyle(.secondary)
            } header: {
                Text("Profile")
            }
            if let p = shown {
                Section("What \u{201C}\(p.name)\u{201D} sets") {
                    ForEach(ProfilePart.allCases, id: \.self) { part in
                        Toggle(isOn: Binding(get: { p.parts.contains(part) }, set: { profiles.setPart(part, on: $0, for: p.id) })) {
                            SettingLabel(part.title, part.detail)
                        }
                    }
                    Text("Parts that are off stay as they are when you switch to \u{201C}\(p.name)\u{201D}.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button("Rename…") { name = p.name; naming = .rename(p.id) }
                        Button("Delete", role: .destructive) { profiles.delete(p.id); selected = nil }
                            .disabled(profiles.profiles.count < 2)
                    }
                }
            }
            Section("Focus and Shortcuts") {
                LabeledContent {
                    Button("Open Focus Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension")!)
                    }
                } label: {
                    SettingLabel("Follow Focus", "In System Settings → Focus, choose a Focus, then Focus filters → Add Filter → Encore, and pick a profile. When that Focus ends, Encore goes back to the profile you had.")
                }
                SettingLabel("Shortcuts and Siri", "Actions \u{201C}Switch Encore Profile\u{201D} and \u{201C}Set Encore Theme\u{201D}. Say \u{201C}Switch Encore to Party\u{201D}.")
            }
            Section("Move to another Mac") {
                LabeledContent {
                    HStack {
                        Button("Export…") { export() }
                        Button("Import…") { pickImport() }
                    }
                } label: {
                    SettingLabel("All settings in one file", "Settings, themes, profiles, shortcuts and presets. Never your sign-in, history or cached songs.")
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .alert(namingTitle, isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Name", text: $name)
            Button(namingButton) { commitName() }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(namingMessage)
        }
        .alert("Import settings?", isPresented: Binding(get: { confirmingImport != nil }, set: { if !$0 { confirmingImport = nil } })) {
            Button("Import and Restart") { if let url = confirmingImport { runImport(url) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your settings, themes, profiles and shortcuts are replaced with the file's. Encore restarts to use them.")
        }
        .alert("Couldn't do that", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var namingTitle: String { if case .rename = naming { "Rename profile" } else { "New profile" } }
    private var namingButton: String { if case .rename = naming { "Rename" } else { "Create" } }
    private var namingMessage: String {
        if case .rename = naming { "" } else { "Starts from your current settings, with every part on." }
    }

    private func commitName() {
        switch naming {
        case .new: selected = profiles.add(named: name.trimmingCharacters(in: .whitespaces))
        case .rename(let id): profiles.rename(id, to: name)
        case nil: break
        }
        naming = nil
    }

    private func export() {
        profiles.saveCurrent()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [SettingsTransfer.type]
        panel.nameFieldStringValue = "Encore Settings.encoresettings"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try SettingsTransfer.export(to: url) } catch { problem = error.localizedDescription }
    }

    private func pickImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [SettingsTransfer.type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        confirmingImport = url
    }

    private func runImport(_ url: URL) {
        do {
            try SettingsTransfer.importFile(from: url)
        } catch {
            problem = error.localizedDescription
            return
        }
        // Start a fresh Encore once this one has quit, so every setting is read again.
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}

/// A profile's card: its name and what it sets; a check on the one in use.
private struct ProfileCard: View {
    let profile: Profile
    let isCurrent: Bool
    let isShown: Bool
    let action: () -> Void

    private var border: Color { isCurrent ? Color.accentColor : Color.primary.opacity(0.12) }
    private var summary: String {
        if profile.parts.count == ProfilePart.allCases.count { return "Everything" }
        return ProfilePart.allCases.filter { profile.parts.contains($0) }.map(\.title).joined(separator: ", ")
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(profile.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                    if isCurrent { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                }
                Text(summary)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(isShown ? 0.08 : 0.03) as Color))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(border, lineWidth: isCurrent ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// View → Profile: switch with ⌃⌘1–9.
struct ProfileMenu: View {
    let profiles: ProfileStore

    private func binding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { id == profiles.currentID }, set: { on in if on { profiles.switchTo(id) } })
    }

    private func shortcut(_ i: Int) -> KeyboardShortcut? {
        guard i < 9 else { return nil }
        return KeyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: [.control, .command])
    }

    var body: some View {
        Menu("Profile") {
            ForEach(Array(profiles.profiles.enumerated()), id: \.element.id) { i, p in
                Toggle(p.name, isOn: binding(p.id))
                    .keyboardShortcut(shortcut(i))
            }
        }
    }
}
