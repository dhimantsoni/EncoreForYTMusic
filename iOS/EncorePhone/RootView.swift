//
//  RootView.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import UIKit
import YTMusicKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Namespace private var player

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Home", systemImage: "house", value: AppTab.home) { page(.home) { FeedPage(title: "Home", isHome: true) } }
            Tab("Explore", systemImage: "safari", value: AppTab.explore) { page(.explore) { FeedPage(title: "Explore", isHome: false) } }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) { page(.library) { LibraryHome() } }
            Tab(value: AppTab.search, role: .search) { page(.search) { SearchPage() } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(MiniPlayerSlot(player: player))
        .fullScreenCover(isPresented: $model.isNowPlayingOpen) {
            NowPlayingView().navigationTransition(.zoom(sourceID: "player", in: player))
        }
        .sheet(isPresented: $model.isSigningIn) { SignInSheet() }
        .overlay(alignment: .top) { NoticeView() }
        .task { await model.start() }
        .onChange(of: model.engine.state) { _, state in
            if case .failed = state { model.notice = "Couldn't play this song" }
        }
    }

    private func page(_ tab: AppTab, @ViewBuilder _ root: () -> some View) -> some View {
        NavigationStack(path: model.path(for: tab)) {
            root().navigationDestination(for: Route.self) { route in
                switch route {
                case .album(let id): AlbumPage(id: id)
                case .playlist(let id): PlaylistPage(id: id)
                case .artist(let id): ArtistPage(id: id)
                case .library(let section): LibrarySectionPage(section: section)
                }
            }
        }
    }
}

/// Shows the mini player above the tab bar, but only once there's a song.
private struct MiniPlayerSlot: ViewModifier {
    @Environment(AppModel.self) private var model
    let player: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: model.engine.currentTrack != nil) { MiniPlayer(player: player) }
        } else {
            content.tabViewBottomAccessory { MiniPlayer(player: player) }
        }
    }
}

struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    let player: Namespace.ID

    var body: some View {
        let engine = model.engine
        HStack(spacing: 4) {
            Button { model.isNowPlayingOpen = engine.currentTrack != nil } label: {
                HStack(spacing: 10) {
                    Artwork(thumbnails: engine.currentTrack?.thumbnails ?? [], size: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(engine.currentTrack?.title ?? "Not playing").font(.subheadline.weight(.medium))
                        if let artist = engine.currentTrack?.artistLine { Text(artist).font(.caption).foregroundStyle(.secondary) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .accessibilityHint("Opens Now playing")
            Button { engine.togglePlayPause() } label: {
                PlayPauseSymbol(engine: engine).font(.title3).frame(width: 44, height: 44).contentShape(.rect)
            }
            Button { engine.next() } label: {
                Image(systemName: "forward.fill").frame(width: 44, height: 44).contentShape(.rect)
            }
            .disabled(!engine.hasNext)
            .accessibilityLabel("Next")
        }
        .buttonStyle(.plain)
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .matchedTransitionSource(id: "player", in: player)
    }
}

struct PlayPauseSymbol: View {
    let engine: PlayerEngine
    var body: some View {
        let showsPause = engine.isPlaying || engine.state == .loading
        Image(systemName: showsPause ? "pause.fill" : "play.fill")
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(showsPause ? "Pause" : "Play")
    }
}

private struct NoticeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let notice = model.notice {
            Text(notice)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .glassEffect()
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: notice) {
                    AccessibilityNotification.Announcement(notice).post()
                    try? await Task.sleep(for: .seconds(2.5))
                    if !Task.isCancelled { withAnimation { model.notice = nil } }
                }
        }
    }
}

/// Settings and the account at the top of each tab. One on each side, so the title between
/// them looks centered as well as being centered.
struct TabToolbar: ToolbarContent {
    let model: AppModel

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Settings", systemImage: "gearshape") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if model.isSignedIn == true {
                    Section(model.account?.name ?? "Signed in") {
                        Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { Task { await model.signOut() } }
                    }
                } else {
                    Button("Sign in", systemImage: "person.crop.circle.badge.plus") { model.isSigningIn = true }
                }
            } label: {
                Label("Account", systemImage: "person.crop.circle")
            }
        }
    }
}
