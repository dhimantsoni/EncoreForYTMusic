//
//  LyricsLook.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/10/26.
//

import NaturalLanguage
import SwiftUI
import Translation

/// How lyrics are drawn (Settings → Playback → Lyrics), passed down from the window.
struct LyricsLook: Equatable {
    /// Times the standard size (26 in Now playing, 22 in the side panel).
    var scale: CGFloat = 1
    var alignment: LyricsAlignment = .left
    var highlight: LyricsHighlight = .white
    var extra: LyricsExtra = .none
    /// Blur on lines that aren't being sung.
    var blur: CGFloat = 2.5
}

extension EnvironmentValues {
    @Entry var lyricsLook = LyricsLook()
    /// The colour of the line being sung (white unless Settings says otherwise).
    @Entry var lyricsHighlightColor: Color = .white
}

extension AppSettings {
    var lyricsLook: LyricsLook {
        LyricsLook(scale: lyricsSize(standard: 100) / 100, alignment: lyricsAlignment,
                   highlight: lyricsHighlight, extra: lyricsExtra, blur: lyricsBlurRadius)
    }
}

/// The smaller line under each lyric line: the words in Latin letters, or translated
/// into your Mac's language with Apple's on-device translation. Nothing leaves this Mac
/// (macOS asks once to download a language it doesn't have yet).
struct LyricsExtras: ViewModifier {
    let lines: [String]
    let extra: LyricsExtra
    @Binding var result: [Int: String]

    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .task(id: "\(extra.rawValue)-\(lines.count)-\(lines.first ?? "")") { prepare() }
            .translationTask(configuration) { session in
                let requests = lines.enumerated().compactMap { i, line -> TranslationSession.Request? in
                    line.trimmingCharacters(in: .whitespaces).isEmpty ? nil
                        : TranslationSession.Request(sourceText: line, clientIdentifier: String(i))
                }
                guard let responses = try? await session.translations(from: requests) else { return }
                var out: [Int: String] = [:]
                for r in responses {
                    guard let id = r.clientIdentifier, let i = Int(id),
                          r.targetText.caseInsensitiveCompare(r.sourceText) != .orderedSame else { continue }
                    out[i] = r.targetText
                }
                result = out
            }
    }

    /// Each word's reading in Latin letters, using macOS's dictionary for the language.
    private static func transcribe(_ line: String, locale: Locale) -> String {
        let text = line as CFString
        let tokenizer = CFStringTokenizerCreate(nil, text, CFRange(location: 0, length: CFStringGetLength(text)),
                                                kCFStringTokenizerUnitWord, locale as CFLocale)
        var words: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(tokenizer).isEmpty {
            if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String {
                words.append(latin)
            } else {
                let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                words.append((line as NSString).substring(with: NSRange(location: range.location, length: range.length)))
            }
        }
        return words.joined(separator: " ")
    }

    private func prepare() {
        result = [:]
        configuration = nil
        switch extra {
        case .none:
            break
        case .romanization:
            // Japanese and Chinese need a reading per word (kanji would otherwise come out
            // as Mandarin); other scripts are spelled letter by letter.
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(lines.joined(separator: "\n"))
            let language = recognizer.dominantLanguage
            let byWord: Locale? = switch language {
            case .japanese?: Locale(identifier: "ja")
            case .simplifiedChinese?, .traditionalChinese?: Locale(identifier: "zh")
            default: nil
            }
            var out: [Int: String] = [:]
            for (i, line) in lines.enumerated() {
                let latin = byWord.map { Self.transcribe(line, locale: $0) } ?? line.applyingTransform(.toLatin, reverse: false)
                guard let plain = latin?.applyingTransform(.stripDiacritics, reverse: false),
                      plain != line, !plain.isEmpty else { continue }
                out[i] = plain
            }
            result = out
        case .translation:
            // Only when the song isn't already in your language.
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(lines.joined(separator: "\n"))
            guard let code = recognizer.dominantLanguage?.rawValue else { return }
            let source = Locale.Language(identifier: code)
            let target = Locale.current.language
            guard source.languageCode != target.languageCode else { return }
            configuration = TranslationSession.Configuration(source: source, target: target)
        }
    }
}
