//
//  LyricsExtras.swift
//  YTMusicClient
//
//  Created by Dhimant Soni on 12/25/26.
//

import NaturalLanguage
import SwiftUI
import Translation

/// A second, smaller line under each lyric line, made on the device.
public enum LyricsExtra: String, CaseIterable, Sendable {
    case none, romanization, translation
}

/// The smaller line under each lyric line: the words in Latin letters, or translated
/// into your device's language with Apple's on-device translation. Nothing leaves the device
/// (it asks once to download a language it doesn't have yet).
struct LyricsExtras: ViewModifier {
    let lines: [String]
    let extra: LyricsExtra
    @Binding var result: [Int: String]

    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .task(id: "\(extra.rawValue)-\(lines.count)-\(lines.first ?? "")") { prepare() }
            .translationTask(configuration) { session in
                // Neither is touched again while the translation runs.
                nonisolated(unsafe) let session = session
                nonisolated(unsafe) let requests = lines.enumerated().compactMap { i, line -> TranslationSession.Request? in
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

    /// Each word's reading in Latin letters, using the system's dictionary for the language.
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
