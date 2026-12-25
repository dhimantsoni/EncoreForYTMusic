//
//  AppModel.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import AVFoundation
import PlayerKit
import SwiftUI
import YTMusicKit

/// A page a tab can open.
enum Route: Hashable {
    case album(String)
    case playlist(String)
    case artist(String)
    case library(LibrarySection)
}

enum AppTab: Hashable { case home, explore, library, search }

/// yt-dlp can't run on an iPhone, so there's nothing to fall back to.
nonisolated struct NoFallback: StreamResolver {
    func resolve(videoId: String) async throws -> ResolvedStream {
        throw StreamError.resolveFailed(videoId: videoId, message: "no stream")
    }
}

@Observable
final class AppModel {
    let settings = Settings()
    let ytmusic: YTMusic
    let engine: PlayerEngine
    let lyrics: LyricsStore

    /// Nil until the saved sign-in has been looked up.
    private(set) var isSignedIn: Bool?
    private(set) var account: AccountInfo?
    /// Changes when someone signs in or out, so pages load again.
    private(set) var session = 0

    var tab = AppTab.home
    var paths: [AppTab: [Route]] = [:]
    var isNowPlayingOpen = false
    var isSigningIn = false
    /// A short message shown over the page for a moment.
    var notice: String?

    /// Likes changed here, over what the pages were loaded with.
    private var ratings: [String: LikeStatus] = [:]

    private let signIn = SignIn()
    private let resolver: NativeResolver
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var pausedByInterruption = false

    init() {
        let signIn = signIn
        ytmusic = YTMusic(authProvider: { signIn.auth })
        let cache = URL.cachesDirectory.appending(path: "Player")
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        resolver = NativeResolver(ytmusic: ytmusic, fallback: NoFallback(), cacheFolder: cache)
        engine = PlayerEngine(streams: StreamCache(resolver: resolver), ytmusic: ytmusic)
        lyrics = LyricsStore(ytmusic: ytmusic)
        engine.prefersSongs = true
        engine.onTrackChange = { [weak self] in self?.songStarted($0) }
        settings.onChange = { [weak self] in self?.applySettings() }
        applySettings()
        setUpAudio()
    }

    // MARK: Sign-in

    func start() async {
        guard isSignedIn == nil else { return }
        await refreshSignIn()
        // Ready before the first tap: the first time on a phone this takes a moment.
        try? await resolver.loadPlayer()
    }

    func refreshSignIn() async {
        let signedIn = await signIn.refresh()
        guard signedIn != isSignedIn else { return }
        isSignedIn = signedIn
        session += 1
        account = signedIn ? try? await ytmusic.accountInfo() : nil
    }

    func signOut() async {
        engine.stop()
        await signIn.signOut()
        isSignedIn = false
        account = nil
        ratings = [:]
        paths = [:]
        session += 1
    }

    // MARK: Playing

    func play(_ tracks: [Track], from index: Int = 0, source: String) {
        guard canPlay else { return }
        engine.play(tracks, startAt: index, source: source)
    }

    func shuffle(_ tracks: [Track], source: String) { play(tracks.shuffled(), source: source) }

    /// A single song from Home or Search: the song, then its radio.
    func playRadio(_ track: Track) {
        guard canPlay else { return }
        Task {
            // The song itself is already playing; only what follows it is missing.
            do { try await engine.playRadio(for: track) } catch { notice = "Couldn't load the radio" }
        }
    }

    func play(_ target: WatchTarget, source: String, shuffled: Bool = false) {
        guard canPlay else { return }
        Task {
            guard let queue = try? await ytmusic.watchQueue(videoId: target.videoId, playlistId: target.playlistId) else {
                notice = "Couldn't play \(source)"
                return
            }
            engine.play(shuffled ? queue.tracks.shuffled() : queue.tracks,
                        continuation: shuffled ? nil : queue.continuation, source: source)
        }
    }

    func playNext(_ track: Track) { queue(track, "Playing next") { engine.playNext([track]) } }
    func addToQueue(_ track: Track) { queue(track, "Added to the queue") { engine.addToQueue([track]) } }

    private func queue(_ track: Track, _ message: String, _ add: () -> Void) {
        guard canPlay else { return }
        if engine.currentTrack == nil { engine.play([track], source: track.title) } else { add(); notice = message }
    }

    /// Only YouTube's Premium streams work on an iPhone, so playing needs a sign-in.
    private var canPlay: Bool {
        #if DEBUG
        if TestStreams.fromEnvironment != nil { return true }
        #endif
        if isSignedIn != true { isSigningIn = true }
        return isSignedIn == true
    }

    // MARK: Pages

    func open(_ route: Route) {
        isNowPlayingOpen = false
        paths[tab, default: []].append(route)
    }

    func path(for tab: AppTab) -> Binding<[Route]> {
        Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 }
    }

    // MARK: Likes

    func isLiked(_ track: Track) -> Bool { (ratings[track.videoId] ?? track.likeStatus) == .like }

    func toggleLike(_ track: Track) {
        let before = ratings[track.videoId]
        let new: LikeStatus = isLiked(track) ? .indifferent : .like
        ratings[track.videoId] = new
        Task {
            do { try await ytmusic.rate(track.videoId, new) } catch {
                ratings[track.videoId] = before
                notice = new == .like ? "Couldn't like \(track.title)" : "Couldn't unlike \(track.title)"
            }
        }
    }

    private func songStarted(_ track: Track?) {
        historyTask?.cancel()
        guard let track, isSignedIn == true else { return }
        historyTask = Task {
            if track.likeStatus == nil, ratings[track.videoId] == nil,
               let status = try? await ytmusic.likeStatus(of: track.videoId), !Task.isCancelled {
                ratings[track.videoId] = status
            }
            // Counts as played after 10 seconds of listening, as in the Mac app.
            while !Task.isCancelled, engine.currentTime < 10 { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled, engine.currentTrack?.videoId == track.videoId, settings.addsPlaysToHistory else { return }
            try? await ytmusic.addToHistory(videoId: track.videoId)
        }
    }

    // MARK: Settings and audio

    private func applySettings() {
        engine.autoplay = settings.autoplay
        engine.crossfade = Crossfade(isOn: settings.crossfade > 0, seconds: max(settings.crossfade, 1))
        var resolver = resolver
        resolver.itags = settings.isHighQuality ? [141, 140] : [140]
        #if DEBUG
        if let test = TestStreams.fromEnvironment {
            engine.volume = 0
            Task { [streams = engine.streams] in await streams.setResolver(test) }
            return
        }
        #endif
        Task { [streams = engine.streams, resolver] in await streams.setResolver(resolver) }
    }

    /// Plays with the phone locked or on silent, and pauses for calls and unplugged headphones.
    private func setUpAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.interrupted(type, resumes: options.contains(.shouldResume)) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { self?.engine.pause() }
        }
    }

    private func interrupted(_ type: AVAudioSession.InterruptionType?, resumes: Bool) {
        switch type {
        case .began:
            pausedByInterruption = engine.isPlaying || engine.state == .loading
            engine.pause()
        case .ended:
            if pausedByInterruption, resumes { engine.resume() }
            pausedByInterruption = false
        default: break
        }
    }
}

#if DEBUG
/// Plays the links in ENCORE_TEST_STREAMS (JSON files from yt-dlp, separated by commas) for
/// every song, silently, to check the app without an account.
nonisolated struct TestStreams: StreamResolver {
    struct Link: Decodable { var id: String, url: URL, ua: String, d: Double }
    let links: [Link]

    static let fromEnvironment: TestStreams? = {
        guard let paths = ProcessInfo.processInfo.environment["ENCORE_TEST_STREAMS"] else { return nil }
        let links = paths.split(separator: ",").compactMap { try? JSONDecoder().decode(Link.self, from: Data(contentsOf: URL(filePath: String($0)))) }
        return links.isEmpty ? nil : TestStreams(links: links)
    }()

    func resolve(videoId: String) async throws -> ResolvedStream {
        let link = links.first { $0.id == videoId } ?? links[0]
        return ResolvedStream(videoId: videoId, url: link.url, httpHeaders: ["User-Agent": link.ua], formatId: "140",
                              bitrateKbps: 128, codec: "mp4a.40.2", duration: link.d)
    }
}
#endif
