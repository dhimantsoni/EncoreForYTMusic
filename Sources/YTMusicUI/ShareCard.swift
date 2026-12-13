//
//  ShareCard.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/13/26.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import YTMusicKit

/// ⋯ → Share card…: a picture of a song to post — square or story-shaped, in three styles,
/// coloured from the artwork. Copy it, save it as PNG, or share it.
struct ShareCardSheet: View {
    let track: Track
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    @AppStorage("shareCardStyle") private var style = ShareCardStyle.artwork
    @AppStorage("shareCardShape") private var shape = ShareCardShape.square
    @AppStorage("shareCardMark") private var showsMark = true
    @State private var artwork: NSImage?
    @State private var color: NSColor?
    @State private var lyric = ""
    @State private var copied = false

    private var card: ShareCardView {
        ShareCardView(track: track, artwork: artwork, color: color, style: style, shape: shape,
                      lyric: lyric, showsMark: showsMark)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 20) {
                // The card is drawn at full size and shown scaled down.
                card
                    .scaleEffect(previewScale, anchor: .topLeading)
                    .frame(width: shape.size.width * previewScale, height: shape.size.height * previewScale,
                           alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                Form {
                    Picker("Style", selection: $style) {
                        ForEach(ShareCardStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker("Shape", selection: $shape) {
                        Text("Square").tag(ShareCardShape.square)
                        Text("Story").tag(ShareCardShape.story)
                    }
                    if style == .lyric {
                        Picker("Line", selection: $lyric) {
                            if lyricLines.isEmpty { Text("No lyrics for this song").tag("") }
                            ForEach(lyricLines, id: \.self) { Text($0).lineLimit(1).tag($0) }
                        }
                    }
                    Toggle("Encore mark", isOn: $showsMark)
                }
                .formStyle(.grouped)
                .frame(width: 300)
            }
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                Spacer()
                if copied { Text("Copied").foregroundStyle(.secondary) }
                Button("Copy", action: copy)
                Button("Save…", action: save)
                if let image = render() {
                    ShareLink(item: Image(nsImage: image), preview: SharePreview(track.title, image: Image(nsImage: image))) {
                        Text("Share…")
                    }
                }
            }
        }
        .padding(20)
        .task(id: track.videoId) {
            if let url = ArtworkLoader.url(for: track, points: 300) { artwork = await ArtworkLoader.shared.image(at: url) }
            color = await ArtworkLoader.shared.accent(for: track)
            await model.lyrics.load(track, duration: track.duration)
            if lyric.isEmpty || !lyricLines.contains(lyric) { lyric = lyricLines.first ?? "" }
        }
    }

    private var previewScale: CGFloat { shape == .story ? 0.3 : 0.38 }

    /// The song's lyric lines, without blanks or repeats, to pick one for the Lyric style.
    private var lyricLines: [String] {
        let all: [String]
        switch model.lyrics.status(for: track.videoId) {
        case .timed(let l): all = l.lines.map(\.text)
        case .plain(let text, _): all = text.components(separatedBy: "\n")
        default: all = []
        }
        var seen = Set<String>()
        return all.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The card as an image at full size (1080 wide).
    private func render() -> NSImage? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        return renderer.nsImage
    }

    private func png() -> Data? {
        guard let image = render(), let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    private func copy() {
        guard let image = render() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        copied = true
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(track.title) — Encore.png".replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let url = panel.url, let data = png() else { return }
        try? data.write(to: url)
    }
}

enum ShareCardStyle: String, CaseIterable {
    case artwork, minimal, lyric
    var title: String { rawValue.capitalized }
}

enum ShareCardShape: String {
    case square, story
    var size: CGSize { self == .square ? CGSize(width: 1080, height: 1080) : CGSize(width: 1080, height: 1920) }
}

/// The card itself, at full size.
struct ShareCardView: View {
    let track: Track
    let artwork: NSImage?
    let color: NSColor?
    let style: ShareCardStyle
    let shape: ShareCardShape
    let lyric: String
    let showsMark: Bool

    private var tint: Color { Color(nsColor: color ?? NSColor(red: 0.55, green: 0.3, blue: 0.2, alpha: 1)) }
    private var story: Bool { shape == .story }
    private var light: Bool { style == .minimal }
    private var ink: Color { light ? Color(white: 0.12) : .white }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            background
            VStack(alignment: .leading, spacing: 0) {
                switch style {
                case .artwork:
                    cover(side: story ? 900 : 640)
                        .frame(maxWidth: .infinity)
                        .padding(.top, story ? 260 : 90)
                    Spacer(minLength: 40)
                case .minimal:
                    Spacer()
                    cover(side: story ? 760 : 560)
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 40)
                case .lyric:
                    Spacer()
                    Text("“\(lyric.isEmpty ? track.title : lyric)”")
                        .font(.system(size: story ? 92 : 76, weight: .semibold, design: .serif))
                        .lineSpacing(10)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(ink)
                    Spacer()
                }
                HStack(alignment: .bottom, spacing: 26) {
                    if style == .lyric { cover(side: 150) }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(track.title).font(.system(size: 60, weight: .bold)).lineLimit(2)
                        Text(subtitle).font(.system(size: 40, weight: .medium)).opacity(0.75).lineLimit(1)
                    }
                    .foregroundStyle(ink)
                    .minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                }
                if showsMark {
                    Text("Encore")
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink.opacity(0.55))
                        .padding(.top, 34)
                }
            }
            .padding(story ? 90 : 80)
        }
        .frame(width: shape.size.width, height: shape.size.height)
        .clipped()
    }

    private var subtitle: String {
        // A self-titled album would only repeat the artist.
        let album = track.album.flatMap { $0.name == track.artistLine ? nil : $0.name }
        return [track.artistLine, album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private var background: some View {
        switch style {
        case .artwork:
            LinearGradient(colors: [tint, tint.mix(with: .black, by: 0.75)], startPoint: .top, endPoint: .bottom)
        case .minimal:
            Color(red: 0.96, green: 0.95, blue: 0.93)
        case .lyric:
            LinearGradient(colors: [tint.mix(with: .black, by: 0.55), tint.mix(with: .black, by: 0.88)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func cover(side: CGFloat) -> some View {
        Group {
            if let artwork { Image(nsImage: artwork).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
            else { tint.opacity(0.6) }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.05, style: .continuous))
        .shadow(color: .black.opacity(light ? 0.18 : 0.35), radius: side * 0.04, y: side * 0.015)
    }
}

#if DEBUG
extension ShareCardView {
    /// YTM_SHARECARD=<folder>: every style and shape of the playing song's card, as PNGs.
    @MainActor static func debugRender(_ track: Track, model: AppModel, to folder: String) async {
        let art = await ArtworkLoader.url(for: track, points: 300).asyncMap { await ArtworkLoader.shared.image(at: $0) } ?? nil
        let color = await ArtworkLoader.shared.accent(for: track)
        for style in ShareCardStyle.allCases {
            for shape in [ShareCardShape.square, .story] {
                let view = ShareCardView(track: track, artwork: art, color: color, style: style, shape: shape,
                                         lyric: "a line from the song goes here", showsMark: true)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 1
                if let tiff = renderer.nsImage?.tiffRepresentation,
                   let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(style.rawValue)-\(shape.rawValue).png"))
                }
            }
        }
        print("sharecard: done"); fflush(stdout)
    }
}

private extension Optional {
    func asyncMap<T>(_ f: (Wrapped) async -> T) async -> T? {
        guard let self else { return nil }
        return await f(self)
    }
}
#endif
