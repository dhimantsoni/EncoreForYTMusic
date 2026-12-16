//
//  DownloadsPage.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/13/26.
//

import SwiftUI
import YTMusicKit

/// Library → Downloads: every song saved on this Mac, newest first. Works with no internet.
struct DownloadsPage: View {
    let model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    private var downloads: DownloadStore { model.downloads }
    private var tracks: [Track] { model.settings.visible(downloads.tracks) }
    private var accent: Color { theme.accent(artwork: nil, dark: colorScheme == .dark) }

    private var details: String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(downloads.totalBytes), countStyle: .file)
        var parts = ["\(tracks.count) song\(tracks.count == 1 ? "" : "s")", size]
        if downloads.pendingCount > 0 { parts.append("\(downloads.pendingCount) downloading") }
        if downloads.isWaitingForWiFi { parts.append("waiting for Wi-Fi") }
        if downloads.isFull { parts.append("storage limit reached") }
        return parts.joined(separator: " • ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CollectionHeader(thumbnails: tracks.first?.thumbnails ?? [],
                                 cover: AnyView(cover), title: "Downloads", owner: "",
                                 details: details, description: "Songs saved on this Mac. They play without internet.",
                                 accent: accent, play: { play(from: 0) }, shuffle: shuffle, startRadio: {},
                                 moreMenu: AnyView(moreMenu))
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 26)
                if tracks.isEmpty {
                    Text("Download songs, albums and playlists from their ⋯ menu to listen without internet.")
                        .themeFont(13)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 28)
                } else {
                    TrackListHeader()
                    LazyVStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.videoId) { index, track in
                            TrackRow(model: model, track: track, number: index + 1, isStriped: index.isMultiple(of: 2),
                                     accent: accent, isSelected: false) {
                                play(from: index)
                            } onSelect: {}
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
            .padding(.bottom, 120)
        }
    }

    private var cover: some View {
        let side: CGFloat = model.settings.headerSize == .compact ? 96 : 220
        return RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(accent.gradient)
            .overlay(Image(systemName: "arrow.down.circle.fill").font(.system(size: side * 0.36)).foregroundStyle(.white))
            .frame(width: side, height: side)
    }

    @ViewBuilder private var moreMenu: some View {
        Button("Remove all downloads…") { confirmRemoveAll() }
            .disabled(!downloads.hasDownloads)
    }

    private func play(from index: Int) {
        guard tracks.indices.contains(index) else { return }
        model.play(tracks, startAt: index, from: "Downloads")
    }

    private func shuffle() {
        guard !tracks.isEmpty else { return }
        model.play(tracks.shuffled(), startAt: 0, from: "Downloads")
    }

    private func confirmRemoveAll() {
        let alert = NSAlert()
        alert.messageText = "Remove all downloads?"
        alert.informativeText = "The songs stay in your library and playlists; only the copies on this Mac are deleted."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { downloads.removeAll() }
    }
}
