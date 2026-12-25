//
//  Downloads.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/25/26.
//

import Foundation
import SwiftUI

/// A small mark after a song's title: saved, or the download's progress.
struct DownloadMark: View {
    let state: DownloadStore.State

    var body: some View {
        switch state {
        case .done:
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                .help("Downloaded").accessibilityLabel("Downloaded")
        case .downloading(let p):
            ProgressView(value: p).progressViewStyle(.circular).controlSize(.mini).frame(width: 12, height: 12)
                .help("Downloading").accessibilityLabel("Downloading")
        case .queued:
            Image(systemName: "arrow.down.circle.dotted").font(.system(size: 11)).foregroundStyle(.tertiary)
                .help("Waiting to download").accessibilityLabel("Waiting to download")
        case .failed(let why):
            Image(systemName: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(.orange)
                .help(why).accessibilityLabel("Download failed: \(why)")
        case .none:
            EmptyView()
        }
    }
}

/// Settings → Storage → Downloads.
struct DownloadSettings: View {
    let downloads: DownloadStore
    @AppStorage(DownloadStore.wifiOnlyKey) private var wifiOnly = false
    @AppStorage(DownloadStore.limitKey) private var limitGB = 0
    @State private var confirming = false

    var body: some View {
        Section {
            HStack {
                SettingLabel("Downloads", "Songs saved to play without internet. Same quality as streaming.")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: Int64(downloads.totalBytes), countStyle: .file))
                    .foregroundStyle(.secondary)
                Button("Remove all…") { confirming = true }
                    .disabled(!downloads.hasDownloads)
            }
            Toggle(isOn: $wifiOnly) {
                SettingLabel("Only download on Wi-Fi or Ethernet", "Waits while you're on a phone hotspot or a metered network.")
            }
            Picker("Storage limit", selection: $limitGB) {
                Text("No limit").tag(0)
                ForEach([1, 2, 5, 10, 20, 50], id: \.self) { Text("\($0) GB").tag($0) }
            }
        } header: {
            Text("Downloads")
        }
        .onChange(of: wifiOnly) { downloads.settingsChanged() }
        .onChange(of: limitGB) { downloads.settingsChanged() }
        .alert("Remove all downloads?", isPresented: $confirming) {
            Button("Remove", role: .destructive) { downloads.removeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The songs stay in your library and playlists; only the copies on this Mac are deleted.")
        }
    }
}
