//
//  FontSearch.swift
//  CoreApps
//

import Foundation

/// Finds faces by what's typed in a search field. Each word must be in the
/// face's names or its format, or be the name of a language the face can
/// write: "dejavu bold", "greek mono".
public struct FontSearch: Sendable {

    /// A word to find, and the languages it's the name of.
    private struct Word: Sendable {
        var text: String
        var languages: Set<String>
    }

    private var words: [Word]

    /// - Parameters:
    ///   - query: What was typed. Nothing finds every face.
    ///   - languages: The languages the faces can write, for those a word
    ///     may name.
    ///   - locale: Whose names for the languages count, besides English.
    public init(_ query: String, languages: Set<String> = [], locale: Locale = .current) {
        words = query.split(whereSeparator: \.isWhitespace).map { word in
            Word(text: String(word), languages: [])
        }
        guard !words.isEmpty, !languages.isEmpty else { return }
        let locales = [Locale(identifier: "en"), locale]
        for language in languages {
            // "zh-tw" is Chinese.
            let code = String(language.prefix { $0 != "-" && $0 != "_" })
            for name in locales.compactMap({ $0.localizedString(forLanguageCode: code) }) {
                for index in words.indices where Self.isSame(words[index].text, name) {
                    words[index].languages.insert(language)
                }
            }
        }
    }

    /// A search among some faces, with the languages they can write.
    public init(_ query: String, among faces: [FontFace], locale: Locale = .current) {
        self.init(query, languages: faces.reduce(into: []) { $0.formUnion($1.languages) }, locale: locale)
    }

    /// Whether the search finds everything.
    public var isEmpty: Bool { words.isEmpty }

    public func matches(_ face: FontFace) -> Bool {
        words.allSatisfy { word in
            [face.family, face.style, face.fullName, face.postScriptName, face.format]
                .contains { $0.map { Self.contains($0, word.text) } ?? false }
                || face.languages.contains(where: word.languages.contains)
        }
    }

    /// The families with a face that's found, each with only those faces.
    public func filter(_ families: [FontFamily]) -> [FontFamily] {
        guard !isEmpty else { return families }
        return families.compactMap { family in
            let faces = family.faces.filter(matches)
            return faces.isEmpty ? nil : FontFamily(name: family.name, faces: faces)
        }
    }

    private static func contains(_ text: String, _ word: String) -> Bool {
        text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func isSame(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
