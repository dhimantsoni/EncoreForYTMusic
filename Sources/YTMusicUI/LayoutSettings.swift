//
//  LayoutSettings.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import SwiftUI

/// Settings → Layout (DESIGN.md → Sidebar layout): the sidebar's rows, playlist order and icon size.
struct LayoutSettings: View {
    @Bindable var sidebar: SidebarLayoutStore

    var body: some View {
        Form {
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
    }

    private func shown(_ entry: SidebarLayout.Entry) -> Binding<Bool> {
        Binding(get: { !sidebar.layout.hidden.contains(entry) },
                set: { if $0 { sidebar.layout.hidden.remove(entry) } else { sidebar.layout.hidden.insert(entry) } })
    }
}
