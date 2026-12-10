//
//  PageLayout.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import SwiftUI

/// The song list's optional columns (Settings → Layout, or right-click a list's header).
public enum SongColumn: String, CaseIterable, Codable, Sendable {
    case artist, album, plays, time

    var title: String {
        switch self {
        case .artist: "Artist"
        case .album: "Album"
        case .plays: "Plays"
        case .time: "Time"
        }
    }
}

/// Album and playlist headers: big artwork with the description, or a short strip.
public enum HeaderSize: String, Codable, Sendable {
    case large, compact
}

extension EnvironmentValues {
    @Entry var songColumns: Set<SongColumn> = Set(SongColumn.allCases)
    @Entry var headerSize: HeaderSize = .large
}

/// Ticks for each column, for a header's right-click menu and Settings.
struct SongColumnToggles: View {
    @Bindable var settings: AppSettings

    var body: some View {
        ForEach(SongColumn.allCases, id: \.self) { column in
            Toggle(column.title, isOn: Binding(
                get: { settings.songColumns.contains(column) },
                set: { if $0 { settings.songColumns.insert(column) } else { settings.songColumns.remove(column) } }))
        }
    }
}
