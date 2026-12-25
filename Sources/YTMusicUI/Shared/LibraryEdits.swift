//
//  LibraryEdits.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import Foundation
import YTMusicKit

/// Changes to the listener's library (DESIGN.md → Likes and playlists, Library and playlist
/// management): liking and disliking songs, saving albums and playlists, subscribing to
/// artists, making, editing and deleting playlists, adding, removing and moving songs, and
/// removing songs from history. Every change goes to YouTube Music straight away; the UI updates first and
/// puts things back with a notice if YouTube refuses.
@MainActor @Observable
public final class LibraryEdits {
    /// A short message shown above the player ("Added to Late night drive").
    public struct Notice: Equatable, Identifiable {
        public let id = UUID()
        public let text: String
    }

    @ObservationIgnored private let ytmusic: YTMusic
    /// Like states changed or looked up in Encore, by video id (rows' own state otherwise).
    private var ratings: [String: LikeStatus] = [:]
    /// Albums (by audio playlist id) and playlists saved or removed in Encore.
    private var saved: [String: Bool] = [:]
    /// Artists (by channel id) subscribed to or unsubscribed in Encore.
    private var subscriptions: [String: Bool] = [:]
    /// Your playlists, for Add to playlist (YouTube Music's order).
    public private(set) var choices: [PlaylistChoice] = []
    public var notice: Notice?
    /// Bumped per playlist id when Encore adds to it or edits its details, so an open page reloads.
    public private(set) var revisions: [String: Int] = [:]
    /// Called after playlists are made, renamed, deleted, saved or removed, so the sidebar
    /// follows. YouTube lists changes a few seconds late, so it says when the list is up to date.
    @ObservationIgnored var onPlaylistsChanged: (_ isCurrent: @escaping ([PlaylistSummary]) -> Bool) -> Void = { _ in }

    init(ytmusic: YTMusic) { self.ytmusic = ytmusic }

    // MARK: Likes

    private func rating(_ track: Track) -> LikeStatus { ratings[track.videoId] ?? track.likeStatus ?? .indifferent }

    public func isLiked(_ track: Track) -> Bool { rating(track) == .like }
    public func isDisliked(_ track: Track) -> Bool { rating(track) == .dislike }

    /// Unliked in Encore since it loaded: Liked music drops the row.
    public func wasUnliked(_ track: Track) -> Bool { ratings[track.videoId].map { $0 != .like } ?? false }

    /// Likes or unlikes the song.
    public func toggleLike(_ track: Track) {
        rate(track, isLiked(track) ? .indifferent : .like)
    }

    /// Dislikes the song, or takes the dislike back.
    public func toggleDislike(_ track: Track) {
        rate(track, isDisliked(track) ? .indifferent : .dislike)
    }

    private func rate(_ track: Track, _ status: LikeStatus) {
        let id = track.videoId, before = rating(track)
        ratings[id] = status
        Task {
            do {
                try await ytmusic.rate(id, status)
            } catch {
                ratings[id] = before
                let verb = switch status {
                case .like: "like"
                case .dislike: "dislike"
                case .indifferent: before == .dislike ? "undo the dislike of" : "unlike"
                }
                show("Couldn't \(verb) \(track.title)")
            }
        }
    }

    /// Asks YouTube whether the song is liked when nothing said so yet (songs started from
    /// search or a card).
    func lookUpLike(_ track: Track) async {
        guard ratings[track.videoId] == nil, track.likeStatus == nil,
              let status = try? await ytmusic.likeStatus(of: track.videoId) else { return }
        if ratings[track.videoId] == nil { ratings[track.videoId] = status }
    }

    // MARK: Library and subscriptions

    /// Whether an album (its audio playlist id) or playlist is in your library; `page` is
    /// what its page said when it loaded.
    public func isSaved(_ playlistId: String, page: Bool?) -> Bool { saved[playlistId] ?? page ?? false }

    /// Adds an album or playlist to your library, or takes it out.
    public func setSaved(_ playlistId: String, _ save: Bool, title: String) {
        let before = saved[playlistId]
        saved[playlistId] = save
        Task {
            do {
                try await ytmusic.setInLibrary(playlistId, save)
                show(save ? "Added to your library" : "Removed from your library")
                // Albums ("OLAK5uy_…") live under Library → Albums, not in the sidebar.
                if !playlistId.hasPrefix("OLAK") {
                    onPlaylistsChanged { $0.contains { $0.playlistId == playlistId } == save }
                }
            } catch {
                saved[playlistId] = before
                show(save ? "Couldn't add \(title) to your library" : "Couldn't remove \(title) from your library")
            }
        }
    }

    public func isSubscribed(_ channelId: String, page: Bool?) -> Bool { subscriptions[channelId] ?? page ?? false }

    public func setSubscribed(_ channelId: String, _ subscribe: Bool, name: String) {
        let before = subscriptions[channelId]
        subscriptions[channelId] = subscribe
        Task {
            do {
                try await ytmusic.setSubscribed(channelId, subscribe)
            } catch {
                subscriptions[channelId] = before
                show(subscribe ? "Couldn't subscribe to \(name)" : "Couldn't unsubscribe from \(name)")
            }
        }
    }

    // MARK: Playlists

    /// Reloads the playlists a song can go in. `videoId` is any song (YouTube asks for one).
    func refreshChoices(videoId: String) async {
        if let found = try? await ytmusic.playlistChoices(for: videoId) { choices = found }
    }

    public func add(_ tracks: [Track], to choice: PlaylistChoice) {
        Task {
            do {
                switch try await ytmusic.addToPlaylist(choice.playlistId, videoIds: tracks.map(\.videoId)) {
                case .added:
                    revisions[choice.playlistId, default: 0] += 1
                    show(tracks.count == 1 ? "Added to \(choice.title)" : "Added \(tracks.count) songs to \(choice.title)")
                case .addedSome(let added, let present):
                    revisions[choice.playlistId, default: 0] += 1
                    show("Added \(added) \(added == 1 ? "song" : "songs") to \(choice.title) (\(present) already there)")
                case .alreadyThere:
                    show(tracks.count == 1 ? "Already in \(choice.title)" : "All already in \(choice.title)")
                }
            } catch {
                show("Couldn't add to \(choice.title)")
            }
        }
    }

    /// A playlist's songs changed outside these edits (Siri): its page reloads.
    func playlistChanged(_ playlistId: String) { revisions[playlistId, default: 0] += 1 }

    /// Makes a playlist with `tracks` in it.
    public func create(title: String, description: String, privacy: PlaylistPrivacy, with tracks: [Track]) {
        Task {
            do {
                let id = try await ytmusic.createPlaylist(title: title, description: description, privacy: privacy,
                                                          videoIds: tracks.map(\.videoId))
                show("Created \(title)")
                onPlaylistsChanged { $0.contains { $0.playlistId == id } }
            } catch {
                show("Couldn't create \(title)")
            }
        }
    }

    /// Removes songs from one of your playlists. Throws so the page can put them back.
    func remove(_ tracks: [Track], from playlistId: String) async throws {
        do {
            try await ytmusic.removeFromPlaylist(playlistId, tracks: tracks)
        } catch {
            show("Couldn't remove \(tracks.count == 1 ? tracks[0].title : "\(tracks.count) songs")")
            throw error
        }
    }

    /// Moves an entry to just before another (`successor`), or to the end.
    func move(_ setVideoId: String, before successor: String?, in playlistId: String) async throws {
        do {
            try await ytmusic.moveInPlaylist(playlistId, setVideoId: setVideoId, before: successor)
        } catch {
            show("Couldn't move the song")
            throw error
        }
    }

    /// Saves a playlist's new name, description or visibility (only what changed).
    func editDetails(_ playlistId: String, title: String?, description: String?, privacy: PlaylistPrivacy?) async throws {
        do {
            try await ytmusic.editPlaylistDetails(playlistId, title: title, description: description, privacy: privacy)
            revisions[playlistId, default: 0] += 1
            if let title { onPlaylistsChanged { $0.first { $0.playlistId == playlistId }?.title == title } }
            show("Saved")
        } catch {
            show("Couldn't save the changes")
            throw error
        }
    }

    /// Deletes one of your playlists.
    func deletePlaylist(_ playlistId: String, title: String) async throws {
        do {
            try await ytmusic.deletePlaylist(playlistId)
            show("Deleted \(title)")
            onPlaylistsChanged { !$0.contains { $0.playlistId == playlistId } }
        } catch {
            show("Couldn't delete \(title)")
            throw error
        }
    }

    /// Removes songs from your history. Throws so the page can put them back.
    func removeFromHistory(_ tracks: [Track]) async throws {
        do {
            try await ytmusic.removeFromHistory(tracks)
        } catch {
            show("Couldn't remove \(tracks.count == 1 ? tracks[0].title : "\(tracks.count) songs") from history")
            throw error
        }
    }

    func show(_ text: String) { notice = Notice(text: text) }

    /// Forgets everything (after signing out or in as someone else).
    func reset() {
        ratings = [:]
        saved = [:]
        subscriptions = [:]
        choices = []
    }
}
