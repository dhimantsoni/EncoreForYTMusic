//
//  FeedPage.swift
//  EncorePhone
//
//  Created by Dhimant Soni on 12/25/26.
//

import PlayerKit
import SwiftUI
import YTMusicKit

/// Home or Explore: YouTube Music's shelves.
struct FeedPage: View {
    @Environment(AppModel.self) private var model
    let title: String
    let isHome: Bool
    @State private var chip: Chip?

    private struct Key: Hashable { var session: Int, chip: String? }

    var body: some View {
        Loadable(id: Key(session: model.session, chip: chip?.params)) {
            isHome ? try await model.ytmusic.home(params: chip?.params) : try await model.ytmusic.explore()
        } content: { feed in
            FeedList(feed: feed, chip: $chip).id(Key(session: model.session, chip: chip?.params))
        }
        .navigationTitle(title)
        .toolbar { AccountButton(model: model) }
    }
}

private struct FeedList: View {
    @Environment(AppModel.self) private var model
    let feed: Feed
    @Binding var chip: Chip?
    @State private var more: [Shelf] = []
    @State private var continuation: String?
    @State private var started = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if !feed.chips.isEmpty { chips }
                ForEach(Array((feed.shelves + more).filter { $0.items.contains(where: \.isShown) }.enumerated()), id: \.offset) { _, shelf in
                    ShelfView(shelf: shelf)
                }
                if let next = started ? continuation : feed.continuation {
                    ProgressView().frame(maxWidth: .infinity).task(id: next) { await loadMore(next) }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(feed.chips) { c in
                    let isOn = chip?.title == c.title
                    Button(c.title) { chip = isOn ? nil : c }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(isOn ? .accentColor : .primary)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal)
        }
    }

    private func loadMore(_ token: String) async {
        let page = try? await model.ytmusic.feedMore(continuation: token)
        guard !Task.isCancelled else { return }
        started = true
        more += page?.shelves ?? []
        continuation = page?.continuation
    }
}

/// One shelf: songs four to a column, or cards, scrolling sideways.
struct ShelfView: View {
    @Environment(AppModel.self) private var model
    let shelf: Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !shelf.title.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if let strapline = shelf.strapline { Text(strapline).font(.subheadline).foregroundStyle(.secondary) }
                    Text(shelf.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Group {
                    if shelf.isSongList { songs } else { cards }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private var tracks: [Track] {
        shelf.items.compactMap { switch $0 { case .song(let t), .video(let t), .episode(let t): t; default: nil } }
    }

    private var songs: some View {
        LazyHStack(alignment: .top, spacing: 16) {
            ForEach(Array(stride(from: 0, to: tracks.count, by: 4)), id: \.self) { start in
                VStack(spacing: 8) {
                    ForEach(tracks[start..<min(start + 4, tracks.count)]) { t in SongRow(track: t) { model.playRadio(t) } }
                }
                .containerRelativeFrame(.horizontal) { width, _ in width * 0.88 }
            }
        }
    }

    private var cards: some View {
        LazyHStack(alignment: .top, spacing: 14) {
            ForEach(Array(shelf.items.filter(\.isShown).enumerated()), id: \.offset) { _, item in Card(item: item).frame(width: 160) }
        }
    }
}
