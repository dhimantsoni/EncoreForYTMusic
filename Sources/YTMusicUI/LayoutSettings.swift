//
//  LayoutSettings.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import SwiftUI

/// Settings → Layout (DESIGN.md → Sidebar layout, Page layout): the sidebar's rows, playlist
/// order and icon size; song list columns, header size and the page Encore opens on.
struct LayoutSettings: View {
    let model: AppModel
    private var sidebar: SidebarLayoutStore { model.sidebar }

    var body: some View {
        @Bindable var sidebar = model.sidebar
        @Bindable var settings = model.settings
        Form {
            Section {
                Picker("Open Encore on", selection: $settings.startPage) {
                    Text("Home").tag("home")
                    Text("Explore").tag("explore")
                    Text("Liked music").tag("liked")
                    Text("Recently added").tag("recentlyAdded")
                    Text("History").tag("history")
                    if !model.playlists.isEmpty {
                        Divider()
                        ForEach(model.playlists) { p in
                            Text(p.title).tag("playlist:" + p.playlistId)
                        }
                    }
                    Divider()
                    Text("The last page you had open").tag("last")
                }
                LabeledContent("Song list columns") {
                    HStack(spacing: 14) {
                        SongColumnToggles(settings: settings)
                            .toggleStyle(.checkbox)
                    }
                }
                Picker("Page headers", selection: $settings.headerSize) {
                    Text("Large").tag(HeaderSize.large)
                    Text("Compact").tag(HeaderSize.compact)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Pages")
            } footer: {
                Text("Plays shows on album pages, where YouTube gives play counts. Right-click a song list's header to change its columns there.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Position", selection: $settings.playerBarPosition) {
                    Text("Floating").tag(PlayerBarPosition.floating)
                    Text("Docked at the bottom").tag(PlayerBarPosition.bottom)
                    Text("Docked at the top").tag(PlayerBarPosition.top)
                }
                Picker("Size", selection: $settings.playerBarSize) {
                    Text("Small").tag(PlayerBarSize.small)
                    Text("Regular").tag(PlayerBarSize.regular)
                    Text("Large").tag(PlayerBarSize.large)
                }
                .pickerStyle(.segmented)
                Picker(selection: $settings.progressStyle) {
                    Text("Line").tag(ProgressStyle.line)
                    Text("Waveform").tag(ProgressStyle.waveform)
                } label: {
                    SettingLabel("Progress", "The waveform downloads each song's audio a second time (a few MB) to draw it, and shows the line until it's ready.")
                }
                .pickerStyle(.segmented)
                Picker("Clicking the artwork", selection: $settings.artworkClick) {
                    ForEach([PlayerBarClick.nowPlaying, .album, .artist, .nothing], id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Clicking the song title", selection: $settings.titleClick) {
                    ForEach([PlayerBarClick.album, .artist, .nowPlaying, .nothing], id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Player bar")
            }

            Section {
                Picker("Style", selection: $settings.miniPlayerStyle) {
                    Text("Compact").tag(MiniPlayerStyle.compact)
                    Text("Artwork").tag(MiniPlayerStyle.artwork)
                }
                .pickerStyle(.segmented)
                Picker("Lyrics", selection: $settings.miniPlayerLyrics) {
                    ForEach(MiniPlayerLyrics.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Stays on top of other windows", isOn: $settings.miniPlayerOnTop)
                MiniPlayerButtonToggles(settings: settings)
            } header: {
                Text("Mini player")
            } footer: {
                Text("Window → Mini player (⇧⌘M). Previous, play and next always show; right-click the mini player for these choices too.")
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(sidebar.layout.order, id: \.self) { entry in
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Toggle(isOn: shown(entry)) {
                            HStack(spacing: 6) {
                                Image(systemName: entry.symbol).frame(width: 20)
                                Text(entry.title)
                            }
                        }
                        .toggleStyle(.checkbox)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    // Drag a row onto another to put it there.
                    .draggable(entry.rawValue) {
                        Label(entry.title, systemImage: entry.symbol).padding(6)
                    }
                    .dropDestination(for: String.self) { items, _ in
                        guard let raw = items.first, let moved = SidebarLayout.Entry(rawValue: raw), moved != entry,
                              let from = sidebar.layout.order.firstIndex(of: moved),
                              let to = sidebar.layout.order.firstIndex(of: entry) else { return false }
                        withAnimation {
                            sidebar.layout.order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
                        }
                        return true
                    }
                }
            } header: {
                Text("Sidebar")
            } footer: {
                Text("Drag to reorder, untick to hide. Your albums and Your artists show what you add with Add to sidebar.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Picker("Sort playlists", selection: $sidebar.layout.sort) {
                    Text("Manual").tag(SidebarLayout.PlaylistSort.manual)
                    Text("Name").tag(SidebarLayout.PlaylistSort.name)
                    Text("Recently played").tag(SidebarLayout.PlaylistSort.recentlyPlayed)
                }
                .pickerStyle(.segmented)
                Picker("Icon size", selection: $sidebar.layout.iconSize) {
                    Text("Small").tag(SidebarLayout.IconSize.small)
                    Text("Medium").tag(SidebarLayout.IconSize.medium)
                    Text("Large").tag(SidebarLayout.IconSize.large)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Pinned playlists stay on top. Drag playlists in the sidebar to put them in your own order; drag the sidebar's edge to change its width.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Button("Restore default sidebar") {
                    sidebar.layout.order = SidebarLayout.Entry.allCases
                    sidebar.layout.hidden = []
                    sidebar.layout.iconSize = .medium
                }
            }
        }
        .formStyle(.grouped)
        .settingsPage()
    }

    private func shown(_ entry: SidebarLayout.Entry) -> Binding<Bool> {
        Binding(get: { !sidebar.layout.hidden.contains(entry) },
                set: { if $0 { sidebar.layout.hidden.remove(entry) } else { sidebar.layout.hidden.insert(entry) } })
    }
}
