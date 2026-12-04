//
//  LibraryEdits.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import Foundation
import YTMusicKit

/// Changes to the listener's library (DESIGN.md → Likes and playlists): liking songs,
/// adding them to playlists, making playlists, and removing or moving songs in their own
/// playlists. Every change goes to YouTube Music straight away; the UI updates first and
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
    private var liked: [String: Bool] = [:]
    /// Your playlists, for Add to playlist (YouTube Music's order).
    public private(set) var choices: [PlaylistChoice] = []
    public var notice: Notice?
    /// Bumped per playlist id when Encore adds to it, so an open page reloads.
    public private(set) var revisions: [String: Int] = [:]
    /// Called after a playlist is made, so the sidebar lists it.
    @ObservationIgnored var onPlaylistsChanged: () -> Void = {}

    init(ytmusic: YTMusic) { self.ytmusic = ytmusic }

    // MARK: Likes

    public func isLiked(_ track: Track) -> Bool {
        liked[track.videoId] ?? (track.likeStatus == .like)
    }

    /// Unliked in Encore since it loaded: Liked music drops the row.
    public func wasUnliked(_ track: Track) -> Bool { liked[track.videoId] == false }

    /// Likes or unlikes the song.
    public func toggleLike(_ track: Track) {
        let id = track.videoId, like = !isLiked(track)
        liked[id] = like
        Task {
            do {
                try await ytmusic.rate(id, like ? .like : .indifferent)
            } catch {
                liked[id] = !like
                show(like ? "Couldn't like \(track.title)" : "Couldn't unlike \(track.title)")
            }
        }
    }

    /// Asks YouTube whether the song is liked when nothing said so yet (songs started from
    /// search or a card).
    func lookUpLike(_ track: Track) async {
        guard liked[track.videoId] == nil, track.likeStatus == nil,
              let status = try? await ytmusic.likeStatus(of: track.videoId) else { return }
        if liked[track.videoId] == nil { liked[track.videoId] = status == .like }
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
                    show("Added to \(choice.title)")
                case .alreadyThere:
                    show("Already in \(choice.title)")
                }
            } catch {
                show("Couldn't add to \(choice.title)")
            }
        }
    }

    /// Makes a playlist with `tracks` in it.
    public func create(title: String, description: String, privacy: PlaylistPrivacy, with tracks: [Track]) {
        Task {
            do {
                _ = try await ytmusic.createPlaylist(title: title, description: description, privacy: privacy,
                                                     videoIds: tracks.map(\.videoId))
                show("Created \(title)")
                if let any = tracks.first { await refreshChoices(videoId: any.videoId) }
                onPlaylistsChanged()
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

    func show(_ text: String) { notice = Notice(text: text) }

    /// Forgets everything (after signing out or in as someone else).
    func reset() {
        liked = [:]
        choices = []
    }
}
