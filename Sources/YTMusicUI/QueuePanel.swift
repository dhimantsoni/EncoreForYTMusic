//
//  QueuePanel.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI
import YTMusicKit

/// The queue panel (DESIGN.md → Queue). "Playing next" holds the listener's own songs,
/// which can be reordered, removed or cleared; below it, autoplay's suggestions, dimmed,
/// with the switch that turns autoplay on and off. Click any song to play it.
struct QueuePanel: View {
    @Bindable var engine: PlayerEngine

    /// Enough suggestions to look ahead without building hundreds of rows.
    private let autoplayShown = 25
    /// The window's side panel lists the songs already played above "Playing next".
    var showsHistory = false

    /// Played songs, oldest first (the last 50).
    private var history: [QueueEntry] {
        guard showsHistory, let current = engine.currentIndex else { return [] }
        return Array(engine.queue[..<current].suffix(50))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !showsHistory {
                header
                    // Lines up with the rows, which the list insets a little.
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }

            List {
                if showsHistory {
                    if !history.isEmpty {
                        Text("History")
                            .font(.system(size: 20, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.bottom, 4)
                            .queueRowStyle()
                            .moveDisabled(true)
                        ForEach(history) { entry in
                            QueueRow(engine: engine, entry: entry, canRemove: false)
                                .opacity(0.7)
                                .queueRowStyle()
                        }
                        .moveDisabled(true)
                    }
                    header
                        .padding(.horizontal, 8)
                        .padding(.top, history.isEmpty ? 0 : 18)
                        .padding(.bottom, 4)
                        .queueRowStyle()
                        .moveDisabled(true)
                }
                if engine.upNext.isEmpty {
                    Text("Songs you add play here")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 8)
                        .queueRowStyle()
                }
                ForEach(engine.upNext) { entry in
                    QueueRow(engine: engine, entry: entry, canRemove: true)
                        .queueRowStyle()
                }
                .onMove(perform: move)

                autoplayHeader
                    .padding(.top, 18)
                    .padding(.bottom, 4)
                    .padding(.horizontal, 8)
                    .queueRowStyle()
                    .moveDisabled(true)

                ForEach(engine.autoplayUpNext.prefix(autoplayShown)) { entry in
                    QueueRow(engine: engine, entry: entry, canRemove: false)
                        .opacity(engine.autoplay ? 0.55 : 0.3)
                        .queueRowStyle()
                }
                .moveDisabled(true)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .mask(QueueEdgeFade())
            .animation(.easeOut(duration: 0.2), value: engine.upNext)
        }
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Playing next")
                    .font(.system(size: 20, weight: .bold))
                if let source = engine.source {
                    Text("From \(source)")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if !engine.upNext.isEmpty {
                Button("Clear") { engine.clearUpNext() }
                    .buttonStyle(PillButtonStyle())
                    .help("Remove your upcoming songs")
            }
        }
    }

    private var autoplayHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Autoplay")
                    .font(.system(size: 13, weight: .semibold))
                Text(engine.autoplay ? "Similar songs keep playing" : "Playback stops after your songs")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            GlassIconButton(symbol: "infinity", help: engine.autoplay ? "Turn off autoplay" : "Turn on autoplay",
                            isOn: engine.autoplay, fillSuffix: false) {
                engine.autoplay.toggle()
            }
        }
    }

    /// `onMove` offsets are within "Playing next", which starts right after the current song.
    private func move(from source: IndexSet, to destination: Int) {
        guard let current = engine.currentIndex else { return }
        let base = current + 1
        engine.move(fromOffsets: IndexSet(source.map { $0 + base }), toOffset: destination + base)
    }
}

// MARK: - Row

private struct QueueRow: View {
    let engine: PlayerEngine
    let entry: QueueEntry
    let canRemove: Bool

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(track: entry.track, size: 36, cornerRadius: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.track.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(entry.track.artistLine)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(.white.opacity(hovering ? 0.1 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { engine.skip(to: entry.id) }
        .contextMenu {
            Button("Play next") {
                if canRemove { engine.remove(entry.id) }
                engine.playNext([entry.track])
            }
            if canRemove {
                Button("Remove from queue") { engine.remove(entry.id) }
            }
            Divider()
            Button("Start radio") { Task { try? await engine.playRadio(for: entry.track) } }
        }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    @ViewBuilder private var trailing: some View {
        if hovering, canRemove {
            HStack(spacing: 10) {
                Button { engine.remove(entry.id) } label: {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 14, weight: .medium))
                }
                .buttonStyle(.plain)
                .help("Remove")
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .help("Drag to reorder")
            }
        } else if let d = entry.track.duration {
            Text(ProgressBar.format(d))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Pieces

private extension View {
    /// Rows sit straight on the blurred artwork: no separators, background or insets.
    func queueRowStyle() -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 1, leading: 0, bottom: 1, trailing: 0))
    }
}

/// A small translucent pill, for "Clear".
private struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.24 : 0.14)))
            .contentShape(Capsule())
    }
}

private struct QueueEdgeFade: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: .white, location: 0),
            .init(color: .white, location: 0.9),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}
