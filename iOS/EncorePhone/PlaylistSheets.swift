//
//  PlaylistSheets.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import SwiftUI
import YTMusicKit

/// Asks which playlist the waiting songs go in. A sheet can't open from behind Now playing,
/// so both it and the main window carry this, and the one in front is active.
struct AddToPlaylist: ViewModifier {
    @Environment(AppModel.self) private var model
    let isActive: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding { isActive ? model.adding : nil } set: { if isActive { model.adding = $0 } }) { songs in
            PlaylistPicker(tracks: songs.tracks)
        }
    }
}

private struct PlaylistPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tracks: [Track]
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            List {
                NavigationLink { PlaylistForm(mode: .new(tracks), isPushed: true) { dismiss() } } label: { Label("New playlist", systemImage: "plus") }
                Section {
                    ForEach(model.edits.choices) { choice in
                        Button {
                            model.edits.add(tracks, to: choice)
                            dismiss()
                        } label: {
                            Label(choice.title, systemImage: "music.note.list")
                        }
                        .tint(.primary)
                    }
                    if isLoading, model.edits.choices.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                }
            }
            .navigationTitle(tracks.count == 1 ? "Add to playlist" : "Add \(tracks.count) songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task {
            if let id = tracks.first?.videoId { await model.edits.refreshChoices(videoId: id) }
            isLoading = false
        }
    }
}

/// Makes a playlist, or changes one's name, description and visibility.
struct PlaylistForm: View {
    enum Mode { case new([Track]), edit(Playlist) }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    let isPushed: Bool
    let onDone: (() -> Void)?
    @State private var title = ""
    @State private var description = ""
    @State private var privacy = PlaylistPrivacy.private
    @State private var isSaving = false
    @FocusState private var isNaming: Bool

    init(mode: Mode, isPushed: Bool = false, onDone: (() -> Void)? = nil) {
        self.mode = mode
        self.isPushed = isPushed
        self.onDone = onDone
        if case .edit(let p) = mode {
            _title = State(initialValue: p.title)
            _description = State(initialValue: p.description ?? "")
            _privacy = State(initialValue: p.privacy ?? .private)
        }
    }

    private var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isNew: Bool { if case .new = mode { true } else { false } }

    var body: some View {
        if isPushed { form } else { NavigationStack { form } }
    }

    private var form: some View {
        Form {
            TextField("Name", text: $title).focused($isNaming)
            TextField("Description", text: $description, axis: .vertical).lineLimit(2...5)
            Picker("Who can see it", selection: $privacy) {
                Text("Only you").tag(PlaylistPrivacy.private)
                Text("Anyone with the link").tag(PlaylistPrivacy.unlisted)
                Text("Everyone").tag(PlaylistPrivacy.public)
            }
        }
        .navigationTitle(isNew ? "New playlist" : "Edit playlist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isPushed { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Create" : "Save", action: save).disabled(name.isEmpty || isSaving)
            }
        }
        .onAppear { if isNew { isNaming = true } }
    }

    private func save() {
        switch mode {
        case .new(let tracks):
            model.edits.create(title: name, description: description, privacy: privacy, with: tracks)
            close()
        case .edit(let p):
            let newTitle = name == p.title ? nil : name
            let newDescription = description == (p.description ?? "") ? nil : description
            // Only touch who can see it when the page said who can, or it was changed here.
            let newPrivacy = privacy == (p.privacy ?? .private) ? nil : privacy
            guard newTitle != nil || newDescription != nil || newPrivacy != nil else { return close() }
            isSaving = true
            Task {
                let saved: Void? = try? await model.edits.editDetails(p.playlistId, title: newTitle, description: newDescription, privacy: newPrivacy)
                isSaving = false
                if saved != nil { close() }
            }
        }
    }

    private func close() { if let onDone { onDone() } else { dismiss() } }
}
