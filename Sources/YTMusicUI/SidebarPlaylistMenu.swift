//
//  SidebarPlaylistMenu.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/6/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// The right-click menu of a playlist in the sidebar (DESIGN.md → Sidebar menus): Play,
/// Shuffle, Start radio; Edit details… and Delete playlist… for yours, Remove from library
/// for ones you saved; Copy playlist link and Share…. Liked music has Play and Shuffle.
struct SidebarPlaylistMenu: View {
    let model: AppModel
    /// nil for Liked music.
    let playlist: PlaylistSummary?
    /// Asks to delete (the sidebar shows the confirmation).
    var onDelete: (PlaylistSummary) -> Void = { _ in }
    /// Asks for a new folder's name, to put this playlist in (the sidebar shows the prompt).
    var onNewFolder: (PlaylistSummary) -> Void = { _ in }

    private var id: String { playlist?.playlistId ?? "LM" }
    private var title: String { playlist?.title ?? "Liked music" }
    /// Yours: the playlists you can add songs to (YouTube lists only your own there).
    private var isYours: Bool { model.edits.choices.contains { $0.playlistId == id } }
    private var link: URL { URL(string: "https://music.youtube.com/playlist?list=\(id)")! }

    var body: some View {
        Button("Play") { play(shuffled: false) }
        Button("Shuffle") { play(shuffled: true) }
        if let playlist {
            Button("Start radio") { startRadio() }
            Divider()
            Button(model.sidebar.isPinned(id) ? "Unpin" : "Pin to top") { model.sidebar.togglePin(id) }
            Menu("Move to folder") {
                ForEach(model.sidebar.layout.folders) { folder in
                    Button(folder.name) { model.sidebar.move(id, to: folder.id) }
                        .disabled(folder.playlistIds.contains(id))
                }
                if !model.sidebar.layout.folders.isEmpty { Divider() }
                Button("New folder…") { onNewFolder(playlist) }
                if model.sidebar.layout.folder(containing: id) != nil {
                    Button("Remove from folder") { model.sidebar.move(id, to: nil) }
                }
            }
            Divider()
            if isYours {
                Button("Edit details…") { editDetails() }
                Button("Delete playlist…") { onDelete(playlist) }
            } else {
                Button("Remove from library") { model.edits.setSaved(id, false, title: title) }
            }
            Divider()
            Button("Copy playlist link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link.absoluteString, forType: .string)
            }
            ShareLink("Share…", item: link, subject: Text(title))
        }
    }

    private func play(shuffled: Bool) {
        Task {
            let songs = id == "LM" ? try? await model.ytmusic.likedSongs(limit: 500)
                                   : try? await model.ytmusic.playlist(id, limit: 500)
            let tracks = model.settings.visible(songs?.tracks ?? [])
            guard !tracks.isEmpty else { return }
            model.sidebar.notePlayed(id)
            model.engine.play(shuffled ? tracks.shuffled() : tracks, source: title)
        }
    }

    private func startRadio() {
        Task {
            guard let queue = try? await model.ytmusic.watchQueue(playlistId: id, radio: true,
                                                                   preferSongs: model.settings.prefersSongs),
                  !queue.tracks.isEmpty else { return }
            model.engine.play(queue.tracks, continuation: queue.continuation, source: "\(title) radio")
        }
    }

    private func editDetails() {
        Task {
            guard let details = try? await model.ytmusic.playlist(id, limit: 1) else { return }
            model.playlistSheet = .edit(PlaylistDraft(playlistId: id, title: details.title,
                                                      description: details.description ?? "",
                                                      privacy: details.privacy ?? .private))
        }
    }
}
