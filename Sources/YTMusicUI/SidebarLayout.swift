//
//  SidebarLayout.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import Foundation
import YTMusicKit

/// What the sidebar shows and in what order (DESIGN.md → Sidebar layout). Kept only in
/// Encore, on this Mac: YouTube Music has no folders, pins or sidebar order.
public struct SidebarLayout: Codable, Equatable, Sendable {
    /// The sidebar's movable rows. Your albums, your artists and Playlists are sections.
    public enum Entry: String, Codable, CaseIterable, Sendable {
        case home, explore, recentlyAdded, artists, albums, songs, liked, history, downloads, yourAlbums, yourArtists, playlists

        var title: String {
            switch self {
            case .yourAlbums: "Your albums"
            case .yourArtists: "Your artists"
            case .playlists: "Playlists"
            default: item?.title ?? ""
            }
        }

        var symbol: String {
            switch self {
            case .yourAlbums: "square.stack"
            case .yourArtists: "music.microphone"
            case .playlists: "music.note.list"
            default: item?.symbol ?? ""
            }
        }

        /// The page a plain row opens.
        var item: SidebarItem? {
            switch self {
            case .home: .home
            case .explore: .explore
            case .recentlyAdded: .recentlyAdded
            case .artists: .artists
            case .albums: .albums
            case .songs: .songs
            case .liked: .liked
            case .history: .history
            case .downloads: .downloads
            case .yourAlbums, .yourArtists, .playlists: nil
            }
        }

        /// Rows next to each other in the same group share a section ("Library" has a heading).
        var group: String {
            switch self {
            case .home, .explore: ""
            case .recentlyAdded, .artists, .albums, .songs, .liked, .history, .downloads: "Library"
            case .yourAlbums: "Your albums"
            case .yourArtists: "Your artists"
            case .playlists: "Playlists"
            }
        }
    }

    public enum PlaylistSort: String, Codable, CaseIterable, Sendable { case manual, name, recentlyPlayed }
    public enum IconSize: String, Codable, CaseIterable, Sendable { case small, medium, large }

    /// An album or artist added to the sidebar.
    public struct Shortcut: Codable, Hashable, Identifiable, Sendable {
        public var browseId: String
        public var title: String
        public var thumbnails: [Thumbnail]
        public var id: String { browseId }
    }

    public struct Folder: Codable, Hashable, Identifiable, Sendable {
        public var id = UUID()
        public var name: String
        public var playlistIds: [String] = []
        public var isExpanded = true
    }

    public var order: [Entry] = Entry.allCases
    public var hidden: Set<Entry> = []
    public var sort = PlaylistSort.manual
    /// Pinned playlists, in the order they were pinned.
    public var pinned: [String] = []
    /// Playlists in the order you dragged them into (manual sort); new ones follow, in YouTube's order.
    public var manualOrder: [String] = []
    public var folders: [Folder] = []
    public var albums: [Shortcut] = []
    public var artists: [Shortcut] = []
    public var iconSize = IconSize.medium

    public init() {}

    /// Older saved layouts may miss rows added since; they go back where they belong.
    mutating func addMissingEntries() {
        for (i, entry) in Entry.allCases.enumerated() where !order.contains(entry) {
            order.insert(entry, at: min(i, order.count))
        }
    }

    /// The visible rows, in runs that share a section.
    var sections: [(group: String, entries: [Entry])] {
        var out: [(group: String, entries: [Entry])] = []
        for e in order where !hidden.contains(e) {
            if let last = out.last, last.group == e.group { out[out.count - 1].entries.append(e) }
            else { out.append((e.group, [e])) }
        }
        return out
    }

    func folder(containing playlistId: String) -> Folder? {
        folders.first { $0.playlistIds.contains(playlistId) }
    }

    /// `playlists` in the chosen order (pins aside).
    func sorted(_ playlists: [PlaylistSummary], lastPlayed: [String: Date]) -> [PlaylistSummary] {
        switch sort {
        case .manual:
            let rank = Dictionary(manualOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
            return playlists.enumerated().sorted { a, b in
                (rank[a.element.playlistId] ?? Int.max, a.offset) < (rank[b.element.playlistId] ?? Int.max, b.offset)
            }.map(\.element)
        case .name:
            return playlists.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .recentlyPlayed:
            return playlists.enumerated().sorted { a, b in
                let da = lastPlayed[a.element.playlistId] ?? .distantPast, db = lastPlayed[b.element.playlistId] ?? .distantPast
                return da != db ? da > db : a.offset < b.offset
            }.map(\.element)
        }
    }
}

/// Keeps the sidebar layout and saves it as it changes.
@MainActor @Observable
public final class SidebarLayoutStore {
    public var layout: SidebarLayout { didSet { save() } }
    /// When each playlist was last played from Encore (for Sort → Recently played).
    public private(set) var lastPlayed: [String: Date] {
        didSet { UserDefaults.standard.set(lastPlayed, forKey: Self.playedKey) }
    }

    private static let key = "sidebarLayout", playedKey = "playlistLastPlayed"

    public init() {
        var l = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SidebarLayout.self, from: $0) } ?? SidebarLayout()
        l.addMissingEntries()
        layout = l
        lastPlayed = UserDefaults.standard.dictionary(forKey: Self.playedKey) as? [String: Date] ?? [:]
    }

    private func save() {
        if let data = try? JSONEncoder().encode(layout) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    // MARK: Playlists

    func notePlayed(_ playlistId: String) { lastPlayed[playlistId] = .now }

    func isPinned(_ id: String) -> Bool { layout.pinned.contains(id) }

    func togglePin(_ id: String) {
        if let i = layout.pinned.firstIndex(of: id) { layout.pinned.remove(at: i) } else { layout.pinned.append(id) }
    }

    /// Puts the playlists you see in a new order (dragging in the sidebar); switches to manual sort.
    func moveLoose(_ ids: [String], from source: IndexSet, to destination: Int) {
        var ids = ids
        ids.move(fromOffsets: source, toOffset: destination)
        let rest = layout.manualOrder.filter { !ids.contains($0) }
        layout.manualOrder = ids + rest
        layout.sort = .manual
    }

    @discardableResult
    func newFolder(_ name: String, with playlistId: String? = nil) -> SidebarLayout.Folder.ID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var folder = SidebarLayout.Folder(name: name)
        layout.folders.append(folder)
        if let playlistId { move(playlistId, to: folder.id) }
        folder = layout.folders.last!
        return folder.id
    }

    /// Moves a playlist into a folder, or out of any folder with nil.
    func move(_ playlistId: String, to folderId: SidebarLayout.Folder.ID?) {
        for i in layout.folders.indices { layout.folders[i].playlistIds.removeAll { $0 == playlistId } }
        if let folderId, let i = layout.folders.firstIndex(where: { $0.id == folderId }) {
            layout.folders[i].playlistIds.append(playlistId)
        }
    }

    func rename(_ folderId: SidebarLayout.Folder.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = layout.folders.firstIndex(where: { $0.id == folderId }) else { return }
        layout.folders[i].name = name
    }

    /// Removes a folder; its playlists go back to the list (nothing is deleted on YouTube).
    func deleteFolder(_ folderId: SidebarLayout.Folder.ID) {
        layout.folders.removeAll { $0.id == folderId }
    }

    // MARK: Albums and artists

    func isInSidebar(_ browseId: String) -> Bool {
        layout.albums.contains { $0.browseId == browseId } || layout.artists.contains { $0.browseId == browseId }
    }

    func toggleAlbum(_ shortcut: SidebarLayout.Shortcut) {
        if let i = layout.albums.firstIndex(where: { $0.browseId == shortcut.browseId }) { layout.albums.remove(at: i) }
        else { layout.albums.append(shortcut) }
    }

    func toggleArtist(_ shortcut: SidebarLayout.Shortcut) {
        if let i = layout.artists.firstIndex(where: { $0.browseId == shortcut.browseId }) { layout.artists.remove(at: i) }
        else { layout.artists.append(shortcut) }
    }
}
