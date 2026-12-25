//
//  TimedLyrics.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/4/26.
//

import Foundation

/// Lyrics timed line by line (YouTube Music) or syllable by syllable (Better Lyrics),
/// as the lyrics panel shows them (DESIGN.md → Lyrics).
public struct TimedLyrics: Hashable, Sendable {
    /// Part of a word, sung from `start` to `end`. `text` keeps the space after it when a
    /// word ends there, so joining a line's syllables gives the line as written.
    public struct Syllable: Hashable, Sendable {
        var text: String
        var start: TimeInterval
        var end: TimeInterval
    }

    public struct Line: Hashable, Sendable {
        var text: String
        var start: TimeInterval
        var end: TimeInterval
        /// Empty when only the line is timed: it lights all at once.
        var syllables: [Syllable] = []
        /// Background vocals, shown smaller under the line.
        var background: [Syllable] = []
        /// Sung by a second singer: the line sits on the right.
        var isSecondSinger = false

        var backgroundText: String { background.map(\.text).joined().trimmingCharacters(in: .whitespaces) }
    }

    var lines: [Line]
    /// Credit shown after the lyrics, e.g. "Source: Musixmatch".
    var source: String?

    var isWordTimed: Bool { lines.contains { !$0.syllables.isEmpty } }

    /// Index of the line being sung at `time`: the last line that has started.
    /// Stays on a line through any gap until the next one starts; nil before the first line.
    func lineIndex(at time: TimeInterval) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }
}

// MARK: - TTML

extension TimedLyrics {
    /// Reads TTML lyrics (Apple's lyric format, as Better Lyrics serves them): `<p>` lines
    /// with `<span begin end>` syllables, a space between spans where a word ends,
    /// `ttm:role="x-bg"` spans for background vocals and `ttm:agent` for the singer.
    /// Nil if the document has no timed lines. Outside entities are never loaded.
    init?(ttml: String, source: String?) {
        let reader = TTMLReader()
        let parser = XMLParser(data: Data(ttml.utf8))
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.delegate = reader
        guard parser.parse() else { return nil }
        let lines = reader.lines.filter { !$0.text.isEmpty }.sorted { $0.start < $1.start }
        guard !lines.isEmpty else { return nil }
        self.init(lines: lines, source: source)
    }

    /// "12.5", "1:02.345", "1:02:03.4" or "12.5s", in seconds.
    static func ttmlTime(_ value: String?) -> TimeInterval? {
        guard var value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if value.hasSuffix("s") { value.removeLast() }
        var seconds: TimeInterval = 0
        for part in value.split(separator: ":", omittingEmptySubsequences: false) {
            guard let number = TimeInterval(part) else { return nil }
            seconds = seconds * 60 + number
        }
        return seconds
    }
}

private final class TTMLReader: NSObject, XMLParserDelegate {
    var lines: [TimedLyrics.Line] = []

    /// Agents named in the head: id → type ("person", "group", "other").
    private var agentTypes: [String: String] = [:]
    private var leadSinger: String?

    private var line: TimedLyrics.Line?
    private var lineText = ""          // text written straight in the <p> (line-timed lyrics)
    private var spanDepth = 0
    private var backgroundDepth: Int?  // span depth where background vocals began
    private var syllable: TimedLyrics.Syllable?

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        switch name {
        case "ttm:agent":
            if let id = attributes["xml:id"] {
                let type = attributes["type"] ?? "person"
                agentTypes[id] = type
                // The first person listed sings lead (v1 in Apple's files).
                if type == "person", leadSinger == nil { leadSinger = id }
            }
        case "p":
            guard let start = TimedLyrics.ttmlTime(attributes["begin"]) else { return }
            let end = TimedLyrics.ttmlTime(attributes["end"]) ?? start
            var new = TimedLyrics.Line(text: "", start: start, end: end)
            if let agent = attributes["ttm:agent"], agentTypes[agent, default: "person"] == "person" {
                if leadSinger == nil { leadSinger = agent }
                new.isSecondSinger = agent != leadSinger
            }
            line = new
            lineText = ""
        case "span" where line != nil:
            spanDepth += 1
            if attributes["ttm:role"] == "x-bg" {
                backgroundDepth = spanDepth
            } else if let start = TimedLyrics.ttmlTime(attributes["begin"]) {
                let end = TimedLyrics.ttmlTime(attributes["end"]) ?? start
                syllable = TimedLyrics.Syllable(text: "", start: start, end: max(end, start))
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard line != nil else { return }
        if syllable != nil {
            syllable?.text += string
        } else if string.allSatisfy(\.isWhitespace) {
            // A space between spans ends a word.
            appendSpace()
        } else {
            lineText += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "span" where line != nil:
            if let done = syllable {
                syllable = nil
                if backgroundDepth != nil { line?.background.append(done) } else { line?.syllables.append(done) }
            }
            if backgroundDepth == spanDepth {
                backgroundDepth = nil
                appendSpace()
            }
            spanDepth -= 1
        case "p":
            guard var done = line else { return }
            line = nil
            if done.syllables.isEmpty, !done.background.isEmpty, lineText.isEmpty {
                // Only background vocals: show them as the line.
                swap(&done.syllables, &done.background)
            }
            done.text = done.syllables.isEmpty
                ? lineText.trimmingCharacters(in: .whitespacesAndNewlines)
                : done.syllables.map(\.text).joined().trimmingCharacters(in: .whitespaces)
            if let last = done.syllables.indices.last {
                done.syllables[last].text = done.syllables[last].text.trimmingCharacters(in: .whitespaces)
            }
            lines.append(done)
        default:
            break
        }
    }

    private func appendSpace() {
        if backgroundDepth != nil {
            if let last = line?.background.indices.last, line?.background[last].text.hasSuffix(" ") == false {
                line?.background[last].text += " "
            }
        } else if let last = line?.syllables.indices.last, line?.syllables[last].text.hasSuffix(" ") == false {
            line?.syllables[last].text += " "
        }
    }
}
