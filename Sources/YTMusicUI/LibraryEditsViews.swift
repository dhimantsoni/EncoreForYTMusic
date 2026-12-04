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
            .font(.system(size: size, weight: .semibold))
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

/// A song's menu items, shared by rows, the capsule and the now-playing view.
struct SongMenuItems: View {
    let track: Track
    let model: AppModel
    /// On your own playlist's page: removes this entry.
    var onRemove: (() -> Void)? = nil

    var body: some View {
        let edits = model.edits
        Button("Play next") { model.engine.playNext([track]) }
        Button("Add to queue") { model.engine.addToQueue([track]) }
        Divider()
        Button(edits.isLiked(track) ? "Unlike" : "Like") { edits.toggleLike(track) }
            .disabled(!model.isSignedIn)
        Menu("Add to playlist") {
            Button("New playlist…") { model.newPlaylistSongs = [track] }
            if !edits.choices.isEmpty { Divider() }
            ForEach(edits.choices) { choice in
                Button(choice.title) { edits.add([track], to: choice) }
            }
        }
        .disabled(!model.isSignedIn)
        if let onRemove {
            Button("Remove from this playlist", action: onRemove)
        }
        Divider()
        Button("Start radio") { Task { try? await model.engine.playRadio(for: track) } }
        Button("Go to album") { if let id = track.album?.id { go(.album(id)) } }
            .disabled(track.album?.id == nil)
        Button("Go to artist") { if let id = track.artists.first(where: { $0.id?.hasPrefix("UC") == true })?.id { go(.artist(id)) } }
            .disabled(!track.artists.contains { $0.id?.hasPrefix("UC") == true })
    }

    private func go(_ item: SidebarItem) {
        model.isNowPlayingOpen = false
        model.open(item)
    }
}

/// The notice above the player ("Added to Late night drive"), gone after a moment.
struct NoticeView: View {
    let edits: LibraryEdits

    var body: some View {
        ZStack {
            if let notice = edits.notice {
                Text(notice.text)
                    .font(.system(size: 12, weight: .medium))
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

/// New playlist…: a name, an optional description and who can see it (private by default).
/// The songs it was opened for go in once it's made.
struct NewPlaylistSheet: View {
    let model: AppModel
    let songs: [Track]

    @State private var name = ""
    @State private var details = ""
    @State private var privacy = PlaylistPrivacy.private
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New playlist").font(.headline)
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
            if !songs.isEmpty {
                Text(songs.count == 1 ? "\(songs[0].title) will be added." : "\(songs.count) songs will be added.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create") {
                    model.edits.create(title: trimmed, description: details, privacy: privacy, with: songs)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}
