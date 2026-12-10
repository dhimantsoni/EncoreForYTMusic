//
//  AppearanceSettings.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings → Appearance (DESIGN.md → Appearance): themes, look, accent, background, text and artwork.
struct AppearanceSettings: View {
    @Bindable var themes: ThemeStore
    @State private var naming = false
    @State private var newName = ""
    @State private var problem: String?

    private static let swatches = ["#E5484D", "#D85A30", "#378ADD", "#1D9E75", "#7F77DD", "#D4537E"]

    private var themeNames: [String] {
        Theme.presets.map(\.name) + themes.saved.map(\.name) + (themes.isCustom ? ["Custom"] : [])
    }

    private var themeChoice: Binding<String> {
        Binding(get: { themes.isCustom ? "Custom" : themes.baseName },
                set: { if $0 != "Custom" { themes.select($0) } })
    }

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: themeChoice) {
                    ForEach(themeNames, id: \.self) { Text($0).tag($0) }
                }
                .modifier(PickerStyleFor(count: themeNames.count))
                Picker("Look", selection: $themes.theme.look) {
                    Text("System").tag(Theme.Look.system)
                    Text("Light").tag(Theme.Look.light)
                    Text("Dark").tag(Theme.Look.dark)
                }
                .pickerStyle(.segmented)
                LabeledContent("Accent color") { accentPicker }
            }

            Section("Background") {
                Picker("Window background", selection: $themes.theme.background) {
                    Text("Plain").tag(Theme.Background.plain)
                    Text("Artwork wash").tag(Theme.Background.wash)
                    Text("Blurred artwork").tag(Theme.Background.blur)
                    Text("Moving colors").tag(Theme.Background.moving)
                }
                LabeledContent("Strength") {
                    Slider(value: $themes.theme.backgroundStrength, in: 0...1).frame(width: 200)
                }
                .disabled(themes.theme.background == .plain)
                LabeledContent("Sidebar see-through") {
                    HStack(spacing: 8) {
                        Text("Solid").font(.caption).foregroundStyle(.secondary)
                        Slider(value: $themes.theme.sidebarGlass, in: 0...1).frame(width: 150)
                        Text("Glass").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Text") {
                Picker("Font", selection: $themes.theme.font) {
                    Text("System").tag(Theme.FontStyle.system)
                    Text("Rounded").tag(Theme.FontStyle.rounded)
                    Text("Serif").tag(Theme.FontStyle.serif)
                    Text("Mono").tag(Theme.FontStyle.mono)
                }
                .pickerStyle(.segmented)
                LabeledContent("Text size") {
                    HStack(spacing: 8) {
                        Text("A").font(.system(size: 10))
                        Slider(value: Binding(get: { Double(themes.theme.textSize) },
                                              set: { themes.theme.textSize = Int($0.rounded()) }),
                               in: 0...4, step: 1).frame(width: 150)
                        Text("A").font(.system(size: 16))
                    }
                }
            }

            Section("Artwork") {
                Picker("Corners", selection: $themes.theme.corners) {
                    Text("Square").tag(Theme.Corners.square)
                    Text("Rounded").tag(Theme.Corners.rounded)
                    Text("Circle").tag(Theme.Corners.circle)
                }
                .pickerStyle(.segmented)
                Toggle("Shadow", isOn: $themes.theme.shadow)
            }

            Section {
                HStack {
                    Text("Themes are files you can share.").foregroundStyle(.secondary)
                    Spacer()
                    Menu("More") {
                        Button("Show themes folder") { themes.revealFolder() }
                        if themes.saved.contains(where: { $0.name == themes.baseName }) {
                            Button("Delete “\(themes.baseName)”") { themes.deleteSaved(themes.baseName) }
                        }
                    }
                    .fixedSize()
                    Button("Import…", action: importTheme)
                    Button("Save as theme…") { newName = ""; naming = true }
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
        .alert("Save as theme", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { run { try themes.saveCurrent(as: newName) } }
        } message: {
            Text("It's saved with your themes and can be shared as a file.")
        }
        .alert("Couldn't use that theme", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var accentPicker: some View {
        HStack(spacing: 8) {
            Button("From artwork") { themes.theme.accent = nil }
                .buttonStyle(.bordered)
                .tint(themes.theme.accent == nil ? .accentColor : nil)
            ForEach(Self.swatches, id: \.self) { hex in
                Button { themes.theme.accent = hex } label: {
                    Circle().fill(Color(hex: hex) ?? .gray)
                        .frame(width: 16, height: 16)
                        .padding(2)
                        .overlay(Circle().strokeBorder(.primary, lineWidth: themes.theme.accent == hex ? 1.5 : 0))
                }
                .buttonStyle(.plain)
                .help(hex)
            }
            ColorPicker("Custom", selection: Binding(
                get: { themes.theme.accentColor ?? .accentColor },
                set: { themes.theme.accent = $0.hexString }), supportsOpacity: false)
                .labelsHidden()
        }
    }

    private func importTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.encoreTheme, .json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        run { try themes.importTheme(from: url) }
    }

    private func run(_ action: () throws -> Void) {
        do { try action() } catch { problem = "It isn't an Encore theme file, or it couldn't be read." }
    }
}

/// Segmented for a few themes, a menu once there are more.
private struct PickerStyleFor: ViewModifier {
    let count: Int
    func body(content: Content) -> some View {
        if count <= 5 { content.pickerStyle(.segmented) } else { content.pickerStyle(.menu) }
    }
}
