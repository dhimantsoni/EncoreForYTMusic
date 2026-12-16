//
//  SidePanel.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/3/26.
//

import AppKit
import PlayerKit
import SwiftUI

/// Lyrics or Playing next beside the page (DESIGN.md → Side panel), opened from the
/// capsule's buttons or the View menu. The page stays visible and usable on the left.
/// Drag its left edge to resize it (280–560pt); the width is kept between launches.
struct SidePanel: View {
    let model: AppModel
    /// The widest the panel may be in this window, so the page keeps room (set by the window).
    var maxWidth: CGFloat = .infinity

    static let widthRange: ClosedRange<CGFloat> = 280...560
    @AppStorage("sidePanelWidth") private var width: Double = 330
    @State private var dragStartWidth: Double?
    @Environment(\.theme) private var theme

    var body: some View {
        // Color.clear keeps the panel (frame, background) even when the lyrics view is empty.
        ZStack(alignment: .top) {
            Color.clear
            if model.isLyricsOpen {
                LyricsPanel(engine: model.engine, store: model.lyrics)
                    .environment(\.lyricsSize, 22)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 90)
                    .overlay {
                        if model.engine.currentTrack == nil {
                            Text("Lyrics show here while a song plays")
                                .themeFont(13)
                                .foregroundStyle(.secondary)
                        }
                    }
            } else {
                QueuePanel(engine: model.engine, showsHistory: true)
                    .padding(.horizontal, 8)
                    .padding(.top, 14)
            }
        }
        .padding(.top, 40) // clear of the toolbar row
        .frame(width: shownWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            // See-through glass like the sidebar (what's behind the window shows, blurred),
            // made more solid by the theme's Sidebar see-through, with a hairline on the left.
            BehindWindowGlass()
                .overlay(Color(nsColor: .windowBackgroundColor).opacity(1 - theme.sidebarGlass))
                .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.08)).frame(width: 1) }
                .ignoresSafeArea()
        }
        .overlay(alignment: .leading) { resizeHandle }
        .environment(\.colorScheme, .dark)
        .transition(.move(edge: .trailing))
    }

    /// The saved width, kept inside the allowed range and what the window leaves room for.
    private var shownWidth: CGFloat {
        min(max(CGFloat(width), Self.widthRange.lowerBound), max(Self.widthRange.lowerBound, maxWidth))
    }

    /// An invisible strip along the left edge with the resize cursor.
    private var resizeHandle: some View {
        Color.clear
            .frame(width: 8)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = dragStartWidth ?? Double(shownWidth)
                        dragStartWidth = start
                        let proposed = CGFloat(start) - drag.translation.width
                        let upper = min(Self.widthRange.upperBound, max(Self.widthRange.lowerBound, maxWidth))
                        width = Double(min(max(proposed, Self.widthRange.lowerBound), upper))
                    }
                    .onEnded { _ in dragStartWidth = nil }
            )
            .ignoresSafeArea()
    }
}

/// The blurred, see-through material macOS uses for sidebars: it shows what's behind the window.
struct BehindWindowGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
