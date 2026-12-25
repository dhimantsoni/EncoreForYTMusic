//
//  LibraryPage.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

struct LibraryHome: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isSignedIn == false {
                ContentUnavailableView {
                    Label("Your library is on YouTube Music", systemImage: "books.vertical")
                } description: {
                    Text("Sign in to see your playlists, albums and songs.")
                } actions: {
                    Button("Sign in") { model.isSigningIn = true }.buttonStyle(.borderedProminent)
                    if model.downloads.hasDownloads { Button("Go to downloads") { model.open(.downloads) } }
                }
            } else {
                List {
                    Section {
                        link(.library(.playlists), "Playlists", "music.note.list")
                        link(.library(.artists), "Artists", "music.microphone")
                        link(.library(.albums), "Albums", "square.stack")
                        link(.library(.songs), "Songs", "music.note")
                        link(.playlist("LM"), "Liked music", "heart")
                        link(.downloads, "Downloads", "arrow.down.circle")
                    }
                    if model.isSignedIn == true { recent }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Library")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { TabToolbar(model: model) }
    }

    private func link(_ route: Route, _ title: String, _ symbol: String) -> some View {
        NavigationLink(value: route) {
            Label { Text(title).font(.title3) } icon: { Image(systemName: symbol).foregroundStyle(.tint) }.padding(.vertical, 4)
        }
    }

    private var recent: some View {
        Section {
            Loadable(id: [model.session, model.libraryRevision]) { try await model.ytmusic.library(.recent).items.filter(\.isShown) } content: { CardGrid(items: $0) }
                .listRowSeparator(.hidden)
        } header: {
            Text("Recent activity").font(.title2.bold()).foregroundStyle(.primary)
        }
    }
}

struct CardGrid: View {
    let items: [SearchResult]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in Card(item: item) }
        }
    }
}

/// All your playlists, albums, artists or songs.
struct LibrarySectionPage: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection
    @State private var isCreating = false

    var body: some View {
        Loadable(id: [model.session, model.libraryRevision]) { try await model.ytmusic.library(section) } content: { SectionList(section: section, page: $0) }
            .navigationTitle(section.rawValue.capitalized)
            .toolbar {
                if section == .playlists {
                    ToolbarItem(placement: .topBarTrailing) { Button("New playlist", systemImage: "plus") { isCreating = true } }
                }
            }
            .sheet(isPresented: $isCreating) { PlaylistForm(mode: .new([])) }
    }
}

private struct SectionList: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection
    @State private var items: [SearchResult]
    @State private var continuation: String?

    init(section: LibrarySection, page: YTMusicKit.LibraryPage) {
        self.section = section
        _items = State(initialValue: page.items.filter(\.isShown))
        _continuation = State(initialValue: page.continuation)
    }

    private var tracks: [Track] { items.compactMap { if case .song(let t) = $0 { t } else { nil } } }

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView("Nothing here yet", systemImage: "music.note", description: Text("What you save on YouTube Music shows up here."))
        } else if section == .songs {
            List {
                PlayButtons { model.play(tracks, source: "Songs") } shuffle: { model.shuffle(tracks, source: "Songs") }.listRowSeparator(.hidden)
                ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in SongRow(track: t) { model.play(tracks, from: i, source: "Songs") } }
                more
            }
            .listStyle(.plain)
        } else if section == .artists {
            List {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in ItemRow(item: item) }
                more
            }
            .listStyle(.plain)
        } else {
            ScrollView {
                CardGrid(items: items).padding()
                more
            }
        }
    }

    @ViewBuilder private var more: some View {
        if let token = continuation {
            ProgressView().frame(maxWidth: .infinity).task(id: token) {
                let page = try? await model.ytmusic.libraryMore(continuation: token)
                guard !Task.isCancelled else { return }
                items += page?.items.filter(\.isShown) ?? []
                continuation = page?.continuation
            }
        }
    }
}
