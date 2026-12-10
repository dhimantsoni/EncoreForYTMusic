//
//  ThemeViews.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import SwiftUI
import YTMusicKit

/// Puts the theme into the environment for a window: its font, text size, accent and design.
struct ThemedRoot: ViewModifier {
    let theme: Theme
    func body(content: Content) -> some View {
        content
            .environment(\.theme, theme)
            .font(theme.font(13))
            .fontDesign(theme.fontDesign)
            .tint(theme.accentColor)
    }
}

extension View {
    func themed(_ theme: Theme) -> some View { modifier(ThemedRoot(theme: theme)) }
}

// MARK: - Page artwork

/// A page's cover, so the window background can use it (pages without one use the playing song's).
struct PageArtwork: Equatable {
    var thumbnails: [Thumbnail]
}

struct PageArtworkKey: PreferenceKey {
    static let defaultValue: PageArtwork? = nil
    static func reduce(value: inout PageArtwork?, nextValue: () -> PageArtwork?) { value = value ?? nextValue() }
}

extension View {
    /// Tells the window background which cover this page shows.
    func pageArtwork(_ thumbnails: [Thumbnail]?) -> some View {
        preference(key: PageArtworkKey.self, value: thumbnails.map(PageArtwork.init))
    }
}

/// The wash of the cover's color at the top of album and playlist pages (Window background → Artwork wash).
struct PageWash: View {
    let tint: NSColor?
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let strength = theme.background == .wash ? theme.backgroundStrength * 2 : 0
        LinearGradient(colors: [Color(nsColor: tint ?? .clear).opacity((colorScheme == .dark ? 0.32 : 0.18) * strength), .clear],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 360)
            .ignoresSafeArea()
            .animation(.easeOut(duration: 0.4), value: tint)
    }
}

// MARK: - Window background

/// Blurred artwork or slowly moving artwork colors behind the pages (Window background).
/// Uses the page's cover, or the playing song's on pages without one.
struct PageBackdrop: View {
    let page: PageArtwork?
    let track: Track?
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False while all of Encore's windows are hidden or covered.
    @State private var isVisible = true
    @State private var image: NSImage?
    @State private var colors: [Color] = []

    private var key: String { page?.thumbnails.first?.url.absoluteString ?? track?.videoId ?? "" }
    private var strength: Double { theme.backgroundStrength }

    var body: some View {
        ZStack {
            switch theme.background {
            case .blur:
                if let image {
                    GeometryReader { geo in
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .blur(radius: 70, opaque: true)
                            .saturation(1.2)
                            .clipped()
                    }
                    .opacity(min(1, strength * (colorScheme == .dark ? 0.75 : 0.8)))
                    .transition(.opacity)
                }
            case .moving:
                if !colors.isEmpty {
                    MovingColors(colors: colors, paused: reduceMotion || !isVisible)
                        .opacity(min(1, strength * (colorScheme == .dark ? 1.2 : 1.0)))
                        .transition(.opacity)
                }
            case .plain, .wash:
                EmptyView()
            }
        }
        .animation(.easeOut(duration: 0.6), value: key)
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
            isVisible = NSApp.occlusionState.contains(.visible)
        }
        .task(id: theme.background == .blur || theme.background == .moving ? key : "") {
            guard theme.background == .blur || theme.background == .moving else { return }
            let loaded: NSImage?
            if let thumbs = page?.thumbnails, let t = thumbs.best(atLeast: 300) ?? thumbs.last {
                loaded = await ArtworkLoader.shared.image(at: t.resized(to: 300))
            } else if let track {
                loaded = await ArtworkLoader.shared.image(for: track, points: 300)
            } else {
                loaded = nil
            }
            image = loaded
            colors = loaded.flatMap(ArtworkPalette.dominantColor).map(Self.palette) ?? []
        }
    }

    /// Three colors around the artwork's main one.
    static func palette(_ base: NSColor) -> [Color] {
        let c = base.usingColorSpace(.deviceRGB) ?? base
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        let make = { (dh: CGFloat, ds: CGFloat, db: CGFloat) in
            Color(hue: (h + dh + 1).truncatingRemainder(dividingBy: 1), saturation: min(1, max(0.25, s + ds)), brightness: min(1, max(0.25, b + db)))
        }
        return [make(0, 0.1, 0), make(0.07, -0.05, 0.15), make(-0.08, 0.05, -0.2)]
    }
}

/// Soft blobs of color drifting slowly; still when `paused`.
private struct MovingColors: View {
    let colors: [Color]
    let paused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: paused)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let d = max(size.width, size.height)
                g.addFilter(.blur(radius: d * 0.12))
                for (i, color) in colors.enumerated() {
                    let p = Double(i) * 2.1
                    let x = size.width * (0.5 + 0.38 * sin(t / (23 + Double(i) * 7) + p))
                    let y = size.height * (0.45 + 0.35 * cos(t / (29 + Double(i) * 5) + p * 1.3))
                    let r = d * (0.32 + 0.06 * Double(i))
                    g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
                }
            }
        }
    }
}

// MARK: - Sidebar

/// Covers the sidebar's glass with the window color as the theme asks (Sidebar see-through).
struct SidebarSolidity: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        if theme.sidebarGlass >= 0.99 {
            content
        } else {
            content
                .scrollContentBackground(.hidden)
                .background(Color(nsColor: .windowBackgroundColor).opacity(1 - theme.sidebarGlass).ignoresSafeArea())
        }
    }
}
