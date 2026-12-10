//
//  VoiceCommands.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/6/26.
//

import Foundation
import PlayerKit
import YTMusicKit

/// What Siri and Shortcuts can ask Encore to do (the app's App Intents call these). Each
/// returns what Siri should say back.
public enum VoiceError: Error, CustomLocalizedStringResourceConvertible {
    case nothingPlaying
    case notSignedIn
    case notFound(String)
    case noPlaylist(String)

    public var localizedStringResource: LocalizedStringResource {
        switch self {
        case .nothingPlaying: "Nothing's playing in Encore."
        case .notSignedIn: "Sign in to YouTube Music in Encore first."
        case .notFound(let query): "Couldn't find \(query) on YouTube Music."
        case .noPlaylist(let name): "You don't have a playlist called \(name)."
        }
    }
}

/// One of your playlists, for Siri and Shortcuts (Liked music included).
public struct VoicePlaylist: Sendable, Hashable {
    public let id: String
    public let title: String
}

public extension AppModel {
    /// The playlists Siri can name: Liked music, then yours as in the sidebar.
    var voicePlaylists: [VoicePlaylist] {
        [VoicePlaylist(id: "LM", title: "Liked music")] + playlists.map { VoicePlaylist(id: $0.playlistId, title: $0.title) }
    }

    /// Plays YouTube Music's top result for `query`: a song (with its radio), an album, an
    /// artist (shuffled) or a playlist.
    func playSearch(_ query: String) async throws -> String {
        let results = Self.bestFirst(try await ytmusic.search(query).items, for: query)
        for result in results {
            switch result {
            case .song(let track), .video(let track):
                try await engine.playRadio(for: track)
                return "Playing \(track.title) by \(track.artistLine)."
            case .album(let summary):
                let album = try await ytmusic.album(summary.browseId)
                let tracks = settings.visible(album.tracks)
                guard !tracks.isEmpty else { continue }
                engine.play(tracks, source: album.title)
                return "Playing \(album.title)."
            case .artist(let summary):
                let artist = try await ytmusic.artist(summary.browseId)
                if let target = artist.shuffle,
                   let queue = try? await ytmusic.watchQueue(videoId: target.videoId, playlistId: target.playlistId),
                   !queue.tracks.isEmpty {
                    engine.play(queue.tracks.shuffled(), source: artist.name)
                } else if !artist.topSongs.isEmpty {
                    engine.play(artist.topSongs.map(\.track).shuffled(), source: artist.name)
                } else { continue }
                return "Shuffling \(artist.name)."
            case .playlist(let summary):
                let playlist = try await ytmusic.playlist(summary.playlistId, limit: 200)
                let tracks = settings.visible(playlist.tracks)
                guard !tracks.isEmpty else { continue }
                engine.play(tracks, source: playlist.title)
                return "Playing \(playlist.title)."
            default:
                continue
            }
        }
        throw VoiceError.notFound(query)
    }

    /// The results with the best match for what was said first. YouTube's own top result
    /// leans on your listening (for "Daft Punk Get Lucky" it can be another Daft Punk song),
    /// so among the first few, the one sharing the most words with `query` wins; ties keep
    /// YouTube's order.
    nonisolated static func bestFirst(_ results: [SearchResult], for query: String) -> [SearchResult] {
        let words = Set(Self.words(query))
        guard !words.isEmpty else { return results }
        let candidates = results.prefix(6).enumerated().map { index, result in
            (index, words.intersection(Self.words(Self.label(result))).count)
        }
        guard let best = candidates.max(by: { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 > $1.0) }), best.1 > 0 else { return results }
        var reordered = results
        reordered.insert(reordered.remove(at: best.0), at: 0)
        return reordered
    }

    private nonisolated static func label(_ result: SearchResult) -> String {
        switch result {
        case .song(let t), .video(let t): "\(t.title) \(t.artistLine)"
        case .album(let a): "\(a.title) \(a.artists.map(\.name).joined(separator: " ")) album"
        case .artist(let a): "\(a.name) artist"
        case .playlist(let p): "\(p.title) playlist"
        default: ""
        }
    }

    private nonisolated static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Plays one of your playlists from the start, or shuffled.
    func playPlaylist(id: String, shuffled: Bool) async throws -> String {
        guard isSignedIn else { throw VoiceError.notSignedIn }
        let playlist = id == "LM" ? try await ytmusic.likedSongs(limit: 500) : try await ytmusic.playlist(id, limit: 500)
        let tracks = settings.visible(playlist.tracks)
        guard !tracks.isEmpty else { throw VoiceError.noPlaylist(playlist.title) }
        let title = id == "LM" ? "Liked music" : playlist.title
        sidebar.notePlayed(id)
        engine.play(shuffled ? tracks.shuffled() : tracks, source: title)
        return shuffled ? "Shuffling \(title)." : "Playing \(title)."
    }

    func pausePlayback() { engine.pause() }
    func resumePlayback() throws {
        guard engine.currentTrack != nil else { throw VoiceError.nothingPlaying }
        engine.resume()
    }
    func skipToNext() throws {
        guard engine.currentTrack != nil else { throw VoiceError.nothingPlaying }
        engine.next()
    }
    func skipToPrevious() throws {
        guard engine.currentTrack != nil else { throw VoiceError.nothingPlaying }
        engine.previous()
    }

    /// Likes the playing song (taking back a dislike).
    func likeCurrentSong() throws -> String {
        let track = try playingTrack(signedIn: true)
        if !edits.isLiked(track) { edits.toggleLike(track) }
        return "Liked \(track.title)."
    }

    /// Dislikes the playing song, which skips it.
    func dislikeCurrentSong() throws -> String {
        let track = try playingTrack(signedIn: true)
        if !edits.isDisliked(track) { toggleDislike(track) }
        return "Disliked \(track.title)."
    }

    func startRadioFromCurrentSong() async throws -> String {
        let track = try playingTrack(signedIn: false)
        try await engine.playRadio(for: track)
        return "Starting a radio from \(track.title)."
    }

    func addCurrentSong(toPlaylist id: String, title: String) async throws -> String {
        let track = try playingTrack(signedIn: true)
        switch try await ytmusic.addToPlaylist(id, videoIds: [track.videoId]) {
        case .alreadyThere: return "\(track.title) is already in \(title)."
        default:
            edits.playlistChanged(id)
            return "Added \(track.title) to \(title)."
        }
    }

    func describeNowPlaying() throws -> String {
        let track = try playingTrack(signedIn: false)
        let artist = track.artistLine
        return artist.isEmpty ? "\(track.title)." : "\(track.title) by \(artist)."
    }

    private func playingTrack(signedIn: Bool) throws -> Track {
        if signedIn, !isSignedIn { throw VoiceError.notSignedIn }
        guard let track = engine.currentTrack else { throw VoiceError.nothingPlaying }
        return track
    }
}
