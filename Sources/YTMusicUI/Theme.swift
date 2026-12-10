//
//  Theme.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Every look setting in one value (DESIGN.md → Appearance). Views read it from the
/// environment (`@Environment(\.theme)`); ThemeStore keeps it and saves it.
public struct Theme: Codable, Equatable, Sendable {
    public enum Look: String, Codable, CaseIterable, Sendable { case system, light, dark }
    public enum Background: String, Codable, CaseIterable, Sendable { case plain, wash, blur, moving }
    public enum FontStyle: String, Codable, CaseIterable, Sendable { case system, rounded, serif, mono }
    public enum Corners: String, Codable, CaseIterable, Sendable { case square, rounded, circle }

    public var look = Look.system
    /// A color as "#RRGGBB", or nil to take each page's color from its artwork.
    public var accent: String?
    public var background = Background.wash
    /// How strong the wash, blur or moving colors are, 0–1 (0.5 is Encore's usual strength).
    public var backgroundStrength = 0.5
    /// 1 is the system's glass sidebar, 0 a solid one.
    public var sidebarGlass = 1.0
    public var font = FontStyle.system
    /// 0–4: extra small, small, medium (normal), large, extra large.
    public var textSize = 2
    public var corners = Corners.rounded
    public var shadow = true

    public init() {}

    // MARK: Presets

    public static let encore = Theme()
    public static let midnight: Theme = {
        var t = Theme()
        t.look = .dark; t.accent = "#7F77DD"; t.background = .blur; t.backgroundStrength = 0.55
        t.sidebarGlass = 0.4; t.font = .rounded
        return t
    }()
    public static let paper: Theme = {
        var t = Theme()
        t.look = .light; t.accent = "#B91C1C"; t.background = .plain
        t.sidebarGlass = 0; t.font = .serif; t.corners = .square; t.shadow = false
        return t
    }()
    public static let presets: [(name: String, theme: Theme)] = [("Encore", .encore), ("Midnight", .midnight), ("Paper", .paper)]

    // MARK: Reading it

    public var textScale: CGFloat { [0.86, 0.93, 1, 1.1, 1.2][max(0, min(4, textSize))] }

    var fontDesign: Font.Design {
        switch font {
        case .system: .default
        case .rounded: .rounded
        case .serif: .serif
        case .mono: .monospaced
        }
    }

    /// The app's font at `size` points (before the text size is applied).
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * textScale, weight: weight, design: fontDesign)
    }

    var accentColor: Color? { accent.flatMap(Color.init(hex:)) }

    /// The accent for a page: the theme's color, else the page's artwork color, else the system accent.
    func accent(artwork: NSColor?, dark: Bool) -> Color {
        accentColor ?? artwork.map { ArtworkPalette.readable($0, dark: dark) } ?? .accentColor
    }

    /// The corner radius for artwork that would otherwise use `radius` at `size` points.
    /// Round artwork (artists) stays round.
    func artworkRadius(_ radius: CGFloat, size: CGFloat) -> CGFloat {
        if radius >= size / 2 - 0.5 { return radius }
        switch corners {
        case .square: return min(radius, 2)
        case .rounded: return radius
        case .circle: return size / 2
        }
    }

    var colorScheme: ColorScheme? {
        switch look {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension EnvironmentValues {
    @Entry public var theme = Theme()
}

extension View {
    /// The theme's font at `size` points, scaled by the text size setting.
    func themeFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        modifier(ThemeFont(size: size, weight: weight))
    }

    /// Artwork's shadow, or none when the theme turns shadows off.
    func artworkShadow(color: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        modifier(ArtworkShadow(color: color, radius: radius, x: x, y: y))
    }
}

private struct ThemeFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View { content.font(theme.font(size, weight)) }
}

private struct ArtworkShadow: ViewModifier {
    let color: Color, radius: CGFloat, x: CGFloat, y: CGFloat
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content.shadow(color: theme.shadow ? color : .clear, radius: theme.shadow ? radius : 0,
                       x: theme.shadow ? x : 0, y: theme.shadow ? y : 0)
    }
}

extension Color {
    /// "#RRGGBB" (or "RRGGBB").
    init?(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(.sRGB, red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// "#RRGGBB" in sRGB.
    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let r = Int((c.redComponent * 255).rounded()), g = Int((c.greenComponent * 255).rounded()), b = Int((c.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

// MARK: - Theme store

extension UTType {
    /// An Encore theme file (.encoretheme, JSON).
    public static let encoreTheme = UTType(exportedAs: "com.dhimantsoni.encore.theme", conformingTo: .json)
}

/// The current theme and the themes you saved (Settings → Appearance). The theme is saved
/// on this Mac; saved themes are .encoretheme files in Application Support/Encore/Themes.
@MainActor @Observable
public final class ThemeStore {
    /// A theme file: a name and the look settings, nothing about your account.
    struct File: Codable {
        var name: String
        var version = 1
        var theme: Theme
    }

    public var theme: Theme { didSet { save(); applyLook() } }
    /// The preset or saved theme `theme` came from ("Encore", "Midnight", a file's name).
    public private(set) var baseName: String { didSet { UserDefaults.standard.set(baseName, forKey: Self.nameKey) } }
    /// Themes you saved or imported, by name.
    public private(set) var saved: [(name: String, theme: Theme)] = []

    /// True once you change something after picking a theme.
    public var isCustom: Bool { theme != named(baseName) }

    static let themeKey = "theme", nameKey = "themeName"

    public init() {
        let d = UserDefaults.standard
        theme = d.data(forKey: Self.themeKey).flatMap { try? JSONDecoder().decode(Theme.self, from: $0) } ?? .encore
        baseName = d.string(forKey: Self.nameKey) ?? "Encore"
        loadSaved()
        applyLook()
    }

    /// Reads the theme again (after a profile switch or an import), and the saved themes.
    func reload() {
        let d = UserDefaults.standard
        theme = d.data(forKey: Self.themeKey).flatMap { try? JSONDecoder().decode(Theme.self, from: $0) } ?? .encore
        baseName = d.string(forKey: Self.nameKey) ?? "Encore"
        loadSaved()
    }

    /// The preset or saved theme called `name`.
    public func named(_ name: String) -> Theme? {
        Theme.presets.first { $0.name == name }?.theme ?? saved.first { $0.name == name }?.theme
    }

    public func select(_ name: String) {
        guard let t = named(name) else { return }
        baseName = name
        theme = t
    }

    // MARK: Files

    static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Encore/Themes", directoryHint: .isDirectory)
    }

    private func loadSaved() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        saved = urls.filter { $0.pathExtension == "encoretheme" }
            .compactMap { url in
                (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(File.self, from: $0) }
            }
            .filter { f in !Theme.presets.contains { $0.name == f.name } }
            .map { ($0.name, $0.theme) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func fileURL(_ name: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return Self.folder.appending(path: safe).appendingPathExtension("encoretheme")
    }

    /// Saves the current theme as `name` and switches to it.
    public func saveCurrent(as name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        try write(File(name: name, theme: theme))
        loadSaved()
        baseName = name
    }

    private func write(_ file: File) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(file).write(to: fileURL(file.name), options: .atomic)
    }

    /// Adds a theme file (from Import… or opened in Finder) and switches to it.
    @discardableResult
    public func importTheme(from url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        if Theme.presets.contains(where: { $0.name == file.name }) { file.name += " (imported)" }
        try write(file)
        loadSaved()
        select(file.name)
        return file.name
    }

    /// Deletes a saved theme's file (moved to the Trash). The current look stays.
    public func deleteSaved(_ name: String) {
        try? FileManager.default.trashItem(at: fileURL(name), resultingItemURL: nil)
        loadSaved()
        if baseName == name { baseName = "Encore" }
    }

    public func revealFolder() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.folder)
    }

    // MARK: Applying

    private func save() {
        if let data = try? JSONEncoder().encode(theme) { UserDefaults.standard.set(data, forKey: Self.themeKey) }
    }

    /// Light or dark for every window and menu, or the system's choice.
    func applyLook() {
        switch theme.look {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
