//
//  LibraryEditsViews.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// The like button (DESIGN.md → Likes and playlists). Liking makes the heart swell a
/// little and settle back (like the capsule's artwork on hover) while it fades to red;
/// unliking just fades it back.
struct HeartButton: View {
    let track: Track?
    let edits: LibraryEdits
    var size: CGFloat = 13
    /// Rows hide the empty heart until they're hovered (`false`); liked songs always show it.
    var showsEmpty = true
    /// In a translucent circle, as the now-playing view's round buttons.
    var circled = false

    @State private var pops = 0

    static let red = Color(red: 1, green: 0.22, blue: 0.37)

    private var liked: Bool { track.map(edits.isLiked) ?? false }

    var body: some View {
        Button {
            guard let track else { return }
            if !liked { pops += 1 }
            edits.toggleLike(track)
        } label: {
            ZStack {
                Image(systemName: "heart")
                    .foregroundStyle(circled ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .opacity(liked ? 0 : (showsEmpty ? 1 : 0))
                Image(systemName: "heart.fill")
                    .foregroundStyle(Self.red)
                    .opacity(liked ? 1 : 0)
            }
            .themeFont(size, .semibold)
            .keyframeAnimator(initialValue: 1.0, trigger: pops) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                SpringKeyframe(1.35, duration: 0.16, spring: .snappy)
                SpringKeyframe(1.0, duration: 0.45, spring: .bouncy)
            }
            .frame(width: circled ? 24 : size + 8, height: circled ? 24 : size + 8)
            .background(.white.opacity(circled ? 0.14 : 0), in: Circle())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.3), value: liked)
        .help(liked ? "Unlike" : "Like")
        .disabled(track == nil)
        .accessibilityLabel(liked ? "Unlike" : "Like")
    }
}

/// What "Remove…" in a song menu takes the songs out of.
struct SongRemoval {
    enum Place { case playlist, history }
    let place: Place
    let action: ([Track]) -> Void

    func label(_ count: Int) -> String {
        switch (place, count) {
        case (.playlist, 1): "Remove from this playlist"
        case (.playlist, _): "Remove \(count) songs from this playlist"
        case (.history, 1): "Remove from history"
        case (.history, _): "Remove \(count) songs from history"
        }
    }
}

/// A song's menu items, shared by rows, the capsule and the now-playing view. With several
/// songs selected it offers only what applies to all of them.
struct SongMenuItems: View {
    let tracks: [Track]
    let model: AppModel
    var removal: SongRemoval? = nil

    var body: some View {
        let edits = model.edits
        let many = tracks.count > 1
        Button("Play next") { model.engine.playNext(tracks) }
        Button("Add to queue") { model.engine.addToQueue(tracks) }
        Divider()
        if !many, let track = tracks.first {
            Button(edits.isLiked(track) ? "Unlike" : "Like") { edits.toggleLike(track) }
                .disabled(!model.isSignedIn)
            Button(edits.isDisliked(track) ? "Undo dislike" : "Dislike") { model.toggleDislike(track) }
                .disabled(!model.isSignedIn)
        }
        AddToPlaylistMenu(title: many ? "Add \(tracks.count) songs to playlist" : "Add to playlist",
                          tracks: tracks, model: model)
        // Download, or Remove download once every one of them is saved.
        if tracks.allSatisfy({ model.downloads.isDownloaded($0.videoId) }) {
            Button(many ? "Remove \(tracks.count) downloads" : "Remove download") { model.downloads.remove(tracks) }
        } else {
            Button(many ? "Download \(tracks.count) songs" : "Download") { model.downloads.download(tracks) }
        }
        if let removal {
            Button(removal.label(tracks.count)) { removal.action(tracks) }
        }
        if !many, let track = tracks.first {
            Divider()
            Button("Start radio") { Task { try? await model.engine.playRadio(for: track) } }
            Button("Go to album") { if let id = track.album?.id { go(.album(id)) } }
                .disabled(track.album?.id == nil)
            Button("Go to artist") { if let id = track.artists.first(where: { $0.id?.hasPrefix("UC") == true })?.id { go(.artist(id)) } }
                .disabled(!track.artists.contains { $0.id?.hasPrefix("UC") == true })
            Divider()
            Button("Share card…") { model.shareCardTrack = track }
        }
    }

    private func go(_ item: SidebarItem) {
        model.isNowPlayingOpen = false
        model.open(item)
    }
}

/// The "…" menu of the song that's playing (the capsule and the now-playing view). Like is
/// the heart beside it; Dislike here, "Undo dislike" once disliked (one rating per song, so
/// liking takes a dislike back and disliking a like). Without `model` (CapsuleLab) only
/// what needs no sign-in.
struct PlayingSongMenuItems: View {
    let track: Track
    let engine: PlayerEngine
    var model: AppModel?

    private var link: URL { URL(string: "https://music.youtube.com/watch?v=\(track.videoId)")! }
    private var artistId: String? { track.artists.first { $0.id?.hasPrefix("UC") == true }?.id }

    var body: some View {
        Button("Start radio") { Task { try? await engine.playRadio(for: track) } }
        if let model {
            AddToPlaylistMenu(title: "Add to playlist", tracks: [track], model: model)
            Button(model.edits.isDisliked(track) ? "Undo dislike" : "Dislike") { model.toggleDislike(track) }
                .disabled(!model.isSignedIn)
            Divider()
            Button("Go to album") { if let id = track.album?.id { go(.album(id), model) } }
                .disabled(track.album?.id == nil)
            Button("Go to artist") { if let artistId { go(.artist(artistId), model) } }
                .disabled(artistId == nil)
        }
        Divider()
        Button("Copy song link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
        }
        ShareLink("Share…", item: link, subject: Text(track.title), message: Text("\(track.title) — \(track.artistLine)"))
        if let model {
            Button("Share card…") { model.isNowPlayingOpen = false; model.isKaraokeOpen = false; model.shareCardTrack = track }
            Divider()
            SleepTimerMenu(timer: model.sleepTimer)
        }
    }

    private func go(_ item: SidebarItem, _ model: AppModel) {
        model.isNowPlayingOpen = false
        model.open(item)
    }
}

/// Add to playlist ▸ New playlist…, then your playlists (less `excluding`, the one you're on).
struct AddToPlaylistMenu: View {
    let title: String
    let tracks: [Track]
    let model: AppModel
    var excluding: String? = nil

    var body: some View {
        Menu(title) {
            Button("New playlist…") { model.playlistSheet = .new(tracks) }
            let choices = model.edits.choices.filter { $0.playlistId != excluding }
            if !choices.isEmpty { Divider() }
            ForEach(choices) { choice in
                Button(choice.title) { model.edits.add(tracks, to: choice) }
            }
        }
        .disabled(!model.isSignedIn || tracks.isEmpty)
    }
}

/// The notice above the player ("Added to Late night drive"), gone after a moment.
struct NoticeView: View {
    let edits: LibraryEdits

    var body: some View {
        ZStack {
            if let notice = edits.notice {
                Text(notice.text)
                    .themeFont(12, .medium)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .modifier(CapsuleGlass())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(notice.id)
                    .task(id: notice.id) {
                        try? await Task.sleep(for: .seconds(2.5))
                        if edits.notice?.id == notice.id { edits.notice = nil }
                    }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: edits.notice)
        .allowsHitTesting(false)
    }
}

/// New playlist… (a name, an optional description and who can see it, private by default;
/// the songs it was opened for go in) and Edit details… (the same fields, for one of your playlists).
struct PlaylistSheet: View {
    let model: AppModel
    let mode: PlaylistSheetMode

    @State private var name = ""
    @State private var details = ""
    @State private var privacy = PlaylistPrivacy.private
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New playlist" : "Edit details").font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text("Rainy afternoons"))
                TextField("Description", text: $details, prompt: Text("Optional"))
                Picker("Visibility", selection: $privacy) {
                    Text("Private").tag(PlaylistPrivacy.private)
                    Text("Unlisted").tag(PlaylistPrivacy.unlisted)
                    Text("Public").tag(PlaylistPrivacy.public)
                }
            }
            .formStyle(.columns)
            if case .new(let songs) = mode, !songs.isEmpty {
                Text(songs.count == 1 ? "\(songs[0].title) will be added." : "\(songs.count) songs will be added.")
                    .themeFont(11)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Create" : "Save", action: done)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty || saving)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            if case .edit(let draft) = mode {
                name = draft.title
                details = draft.description
                privacy = draft.privacy
            }
        }
    }

    private var isNew: Bool { if case .new = mode { true } else { false } }

    private func done() {
        switch mode {
        case .new(let songs):
            model.edits.create(title: trimmed, description: details, privacy: privacy, with: songs)
            dismiss()
        case .edit(let draft):
            // Only what changed goes to YouTube; the sheet stays up until it's saved.
            let title = trimmed == draft.title ? nil : trimmed
            let description = details == draft.description ? nil : details
            let visibility = privacy == draft.privacy ? nil : privacy
            guard title != nil || description != nil || visibility != nil else { dismiss(); return }
            saving = true
            Task {
                do {
                    try await model.edits.editDetails(draft.playlistId, title: title, description: description, privacy: visibility)
                    dismiss()
                } catch {
                    saving = false
                }
            }
        }
    }
}
