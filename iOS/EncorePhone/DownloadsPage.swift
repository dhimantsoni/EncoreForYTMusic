//
//  DownloadsPage.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI
import YTMusicKit

/// A small mark after a song's title: saved, or the download's progress.
struct DownloadMark: View {
    let state: DownloadStore.State

    var body: some View {
        switch state {
        case .done: mark("arrow.down.circle.fill", "Downloaded")
        case .downloading(let p): mark("arrow.down.circle", "Downloading, \(Int(p * 100)) percent").symbolEffect(.pulse)
        case .queued: mark("arrow.down.circle.dotted", "Waiting to download")
        case .failed(let why): mark("exclamationmark.circle", why).foregroundStyle(.orange)
        case .none: EmptyView()
        }
    }

    private func mark(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol).font(.caption).foregroundStyle(.secondary).accessibilityLabel(label)
    }
}

/// Downloads a playlist or album, or removes it from this iPhone.
struct DownloadButton: View {
    @Environment(AppModel.self) private var model
    let kind: DownloadStore.Collection.Kind
    let id: String
    let title: String
    let thumbnails: [Thumbnail]
    let tracks: [Track]

    var body: some View {
        if model.downloads.isCollectionDownloaded(id) {
            Button("Remove download", systemImage: "arrow.down.circle.fill") { model.downloads.removeCollection(id) }
        } else {
            Button("Download", systemImage: "arrow.down.circle") {
                model.download(kind, id: id, title: title, thumbnails: thumbnails, tracks: tracks)
            }
        }
    }
}

/// Everything saved on this iPhone. Works with no connection.
struct DownloadsPage: View {
    @Environment(AppModel.self) private var model
    @State private var isRemovingAll = false

    var body: some View {
        let store = model.downloads, tracks = store.tracks, collections = store.collections
        List {
            if store.isWaitingForWiFi, store.pendingCount > 0 { Label("Waiting for Wi-Fi", systemImage: "wifi").foregroundStyle(.secondary) }
            if store.isFull, store.pendingCount > 0 { Label("Storage limit reached", systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(.secondary) }
            if !collections.isEmpty {
                Section("Playlists and albums") {
                    ForEach(collections) { c in
                        let saved = store.tracks(in: c.id)
                        NavigationLink(value: Route.downloaded(c.id)) {
                            HStack(spacing: 12) {
                                Artwork(thumbnails: saved.first?.thumbnails ?? c.thumbnails, size: 48)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.title).lineLimit(1)
                                    Text(saved.count == c.videoIds.count ? songs(saved.count) : "\(saved.count) of \(songs(c.videoIds.count))")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { $0.map { collections[$0].id }.forEach(store.removeCollection) }
                }
            }
            if !tracks.isEmpty {
                Section {
                    PlayButtons { model.play(tracks, source: "Downloads") } shuffle: { model.shuffle(tracks, source: "Downloads") }.listRowSeparator(.hidden)
                    ForEach(Array(tracks.enumerated()), id: \.element.id) { i, track in
                        SongRow(track: track) { model.play(tracks, from: i, source: "Downloads") }
                    }
                    .onDelete { store.remove($0.map { tracks[$0] }) }
                } header: {
                    Text("Songs")
                } footer: {
                    Text("\(songs(tracks.count)), \(ByteCountFormatter.string(fromByteCount: Int64(store.totalBytes), countStyle: .file))").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if tracks.isEmpty, collections.isEmpty {
                if store.pendingCount > 0 {
                    if !store.isWaitingForWiFi { ProgressView("Downloading \(songs(store.pendingCount))") }
                } else {
                    ContentUnavailableView("No downloads", systemImage: "arrow.down.circle",
                                           description: Text("Choose Download from a song, album or playlist's menu to listen without internet."))
                }
            }
        }
        .navigationTitle("Downloads")
        .toolbar {
            if store.hasDownloads {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Remove all downloads…", systemImage: "trash", role: .destructive) { isRemovingAll = true }
                    }
                }
            }
        }
        .confirmationDialog("Remove all downloads?", isPresented: $isRemovingAll, titleVisibility: .visible) {
            Button("Remove all", role: .destructive) { store.removeAll() }
        } message: {
            Text("The songs stay in your library and playlists. Only the copies on this iPhone are deleted.")
        }
    }
}

private func songs(_ count: Int) -> String { count == 1 ? "1 song" : "\(count) songs" }

/// A downloaded playlist or album.
struct DownloadedPage: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        let title = model.downloads.collections.first { $0.id == id }?.title ?? "Downloads"
        let tracks = model.downloads.tracks(in: id)
        List {
            if !tracks.isEmpty {
                PlayButtons { model.play(tracks, source: title) } shuffle: { model.shuffle(tracks, source: title) }.listRowSeparator(.hidden)
            }
            ForEach(Array(tracks.enumerated()), id: \.offset) { i, track in SongRow(track: track) { model.play(tracks, from: i, source: title) } }
        }
        .listStyle(.plain)
        .overlay { if tracks.isEmpty { ContentUnavailableView("Nothing downloaded yet", systemImage: "arrow.down.circle") } }
        .navigationTitle(title)
    }
}
