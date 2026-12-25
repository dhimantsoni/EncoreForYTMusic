//
//  SearchPage.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

struct SearchPage: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var filter = Filter.all
    @State private var results: [SearchResult]?
    @State private var failed = false
    @AppStorage("recentSearches") private var recent = ""

    enum Filter: String, CaseIterable {
        case all = "All", songs = "Songs", albums = "Albums", artists = "Artists", playlists = "Playlists"
        var value: SearchFilter? {
            switch self {
            case .all: nil
            case .songs: .songs
            case .albums: .albums
            case .artists: .artists
            case .playlists: .communityPlaylists
            }
        }
    }

    private struct Query: Hashable { var text: String, filter: Filter }
    private var recents: [String] { recent.split(separator: "\n").map(String.init) }
    private var trimmed: String { text.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        List {
            if trimmed.isEmpty {
                if !recents.isEmpty {
                    Section {
                        ForEach(recents, id: \.self) { term in Button { text = term } label: { Label(term, systemImage: "clock") }.tint(.primary) }
                    } header: {
                        HStack {
                            Text("Recent searches")
                            Spacer()
                            Button("Clear") { recent = "" }.font(.subheadline)
                        }
                    }
                }
            } else if let results {
                ForEach(Array(results.enumerated()), id: \.offset) { _, item in ItemRow(item: item) }
            }
        }
        .listStyle(.plain)
        .overlay {
            if trimmed.isEmpty {
                if recents.isEmpty { ContentUnavailableView("Search YouTube Music", systemImage: "magnifyingglass", description: Text("Songs, albums, artists and playlists")) }
            } else if failed {
                ContentUnavailableView("Couldn't search", systemImage: "wifi.exclamationmark", description: Text("Check your connection and try again."))
            } else if let results {
                if results.isEmpty { ContentUnavailableView.search(text: trimmed) }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, prompt: "Songs, albums, artists")
        .searchScopes($filter, activation: .onSearchPresentation) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
        .onSubmit(of: .search) { remember() }
        .task(id: Query(text: trimmed, filter: filter)) { await search() }
    }

    private func search() async {
        failed = false
        guard !trimmed.isEmpty else { results = nil; return }
        try? await Task.sleep(for: .milliseconds(350)) // until typing pauses
        guard !Task.isCancelled else { return }
        do {
            let found = try await model.ytmusic.search(trimmed, filter: filter.value).items.filter(\.isShown)
            if !Task.isCancelled { results = found }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func remember() {
        guard !trimmed.isEmpty else { return }
        recent = ([trimmed] + recents.filter { $0 != trimmed }).prefix(10).joined(separator: "\n")
    }
}
