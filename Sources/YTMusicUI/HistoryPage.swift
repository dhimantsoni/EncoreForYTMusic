//
//  HistoryPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// Library → History (DESIGN.md → Library and playlist management): what you've played,
/// in YouTube Music's groups ("Today", "Yesterday", …). Songs can be selected, played
/// from, and removed from history.
struct HistoryPage: View {
    @Environment(\.theme) private var theme
    let model: AppModel

    @State private var sections: [HistorySection] = []
    @State private var loaded = false
    @State private var failed = false
    @State private var selection = TrackSelection()

    /// Every row in page order with its key (its history token, unique per play).
    private var rows: [(key: String, track: Track)] {
        sections.enumerated().flatMap { s, section in
            model.settings.visible(section.tracks).enumerated().map { i, t in (key: t.historyToken ?? "\(s)-\(i)", track: t) }
        }
    }

    var body: some View {
        let rows = rows
        let order = rows.map(\.key)
        let numbers = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("History")
                        .themeFont(30, .bold)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 14)
                    if failed {
                        Text("Couldn't load your history. Check your connection and try again.")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 28)
                    } else if loaded && rows.isEmpty {
                        Text("Songs you play show up here.")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 28)
                    }
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(sections.enumerated()), id: \.offset) { s, section in
                            let sectionRows = rows.filter { row in section.tracks.contains { $0 == row.track } }
                            if !sectionRows.isEmpty {
                                Text(section.title)
                                    .themeFont(13, .semibold)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.top, s == 0 ? 0 : 18)
                                    .padding(.bottom, 6)
                                ForEach(sectionRows, id: \.key) { row in
                                    let index = numbers[row.key] ?? 0
                                    let isSelected = selection.contains(row.key)
                                    TrackRow(model: model, track: row.track, number: index + 1,
                                             isStriped: index.isMultiple(of: 2), accent: theme.accentColor ?? .accentColor, isSelected: isSelected,
                                             menuTracks: isSelected && selection.count > 1 ? selectedTracks(rows) : nil,
                                             removal: SongRemoval(place: .history) { remove($0) }) {
                                        play(from: index)
                                    } onSelect: {
                                        selection.click(row.key, in: order)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .modifier(TrackListKeys(isEnabled: !model.isNowPlayingOpen) { step, extending in
                if let key = selection.move(by: step, extending: extending, in: order) {
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(key) }
                }
            } onReturn: {
                if let key = selection.cursor ?? selection.ordered(order).first, let i = numbers[key] { play(from: i) }
            } onSelectAll: {
                selection.selectAll(order)
            })
        }
        .defaultScrollAnchor(.top)
        .contentMargins(.bottom, 96, for: .scrollContent)
        .task { await load() }
        .onChange(of: selection, initial: true) { _, _ in updateRemoveSelection() }
        .onChange(of: order) { _, new in selection.keep(new) }
        .onDisappear { model.removeSelection = nil }
    }

    private func load() async {
        do {
            sections = try await model.ytmusic.history()
            failed = false
        } catch {
            failed = sections.isEmpty
        }
        loaded = true
    }

    /// Plays from that song on, through the rest of the history.
    private func play(from index: Int) {
        let tracks = rows.map(\.track)
        guard tracks.indices.contains(index) else { return }
        model.play(tracks, startAt: index, from: "History")
    }

    private func selectedTracks(_ rows: [(key: String, track: Track)]) -> [Track] {
        rows.filter { selection.contains($0.key) }.map(\.track)
    }

    private func updateRemoveSelection() {
        let selected = selectedTracks(rows)
        guard !selected.isEmpty else {
            model.removeSelection = nil
            return
        }
        let label = SongRemoval(place: .history) { _ in }.label(selected.count)
        model.removeSelection = SelectionRemoval(label: label) { remove(selected) }
    }

    /// Takes the songs off the page at once and out of your history, putting them back if
    /// YouTube refuses.
    private func remove(_ removed: [Track]) {
        let tokens = Set(removed.compactMap(\.historyToken))
        guard !tokens.isEmpty else { return }
        let before = sections
        sections = sections.compactMap { section in
            var section = section
            section.tracks.removeAll { $0.historyToken.map(tokens.contains) ?? false }
            return section.tracks.isEmpty ? nil : section
        }
        Task {
            do {
                try await model.edits.removeFromHistory(removed)
            } catch {
                sections = before
            }
        }
    }
}
