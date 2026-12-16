//
//  FontCategory.swift
//  CoreApps
//

import Foundation

/// What a font's letters look like, broadly: what to look for a font by.
public enum FontCategory: String, CaseIterable, Hashable, Sendable {

    case sansSerif
    case serif
    /// Drawn as if written by hand, joined or not.
    case script
    /// For titles and ornament rather than for reading.
    case display
    /// Pictures and signs rather than letters.
    case symbol

    /// The category the font's maker gives it in the `OS/2` table.
    ///
    /// - Parameters:
    ///   - familyClass: IBM's family class, with the subclass in its lower
    ///     byte. Most fonts leave it at 0.
    ///   - panose: The ten PANOSE digits, whose first says what the others
    ///     mean.
    init?(familyClass: UInt16, panose: [UInt8]) {
        // Fonts that aren't for text at all are often given the class of
        // one that is, so what PANOSE says of those counts first.
        switch panose.first {
        case 3: self = .script; return
        case 4: self = .display; return
        case 5: self = .symbol; return
        default: break
        }
        switch familyClass >> 8 {
        // Oldstyle, transitional, modern, Clarendon, slab and freeform.
        case 1 ... 5, 7: self = .serif
        case 8: self = .sansSerif
        case 9: self = .display
        case 10: self = .script
        case 12: self = .symbol
        default:
            guard panose.count == 10 else { return nil }
            switch (panose[0], panose[1]) {
            // Latin text, by the kind of its serifs.
            case (2, 2 ... 10): self = .serif
            case (2, 11 ... 15): self = .sansSerif
            default: return nil
            }
        }
    }

    /// The category a family's name gives away, for fonts that say nothing
    /// else: "Some Sans", "Some Serif".
    init?(familyName: String) {
        let words = Self.words(of: familyName)
        // "Sans Serif" is sans.
        if words.contains("sans") {
            self = .sansSerif
        } else if words.contains("serif") {
            self = .serif
        } else if words.contains("script") || words.contains("handwriting") {
            self = .script
        } else if words.contains("display") {
            self = .display
        } else {
            return nil
        }
    }

    /// Whether a family's name says it's of symbols: "Some Sans Symbols".
    /// Such a font often says of itself what the text font it goes with does,
    /// so its name is to be believed over its file.
    static func isOfSymbols(familyName: String) -> Bool {
        !words(of: familyName).isDisjoint(with: ["symbol", "symbols", "emoji", "icons", "ornaments", "dingbats"])
    }

    private static func words(of name: String) -> Set<Substring> {
        Set(name.lowercased().split { !$0.isLetter })
    }
}

extension [FontFace] {

    /// The faces with what their files say they look like, reading each file
    /// once: the category, and whether they're of fixed width where the
    /// platform didn't find them to be.
    func describedByFiles() -> [FontFace] {
        var faces = self
        for (file, indices) in Dictionary(grouping: indices, by: { self[$0].file }) {
            let font = OpenTypeFile(contentsOf: file)
            for index in indices {
                let face = faces[index]
                let described = font?.face(for: face)
                faces[index].category = FontCategory.isOfSymbols(familyName: face.family)
                    ? .symbol
                    : described?.category ?? FontCategory(familyName: face.family)
                // Pictures of one width, such as emoji, are no use in a
                // terminal. fontconfig knows emoji as the language "und-zsye".
                let isOfPictures = faces[index].category == .symbol
                    || !face.languages.isEmpty && face.languages.allSatisfy { $0.hasPrefix("und") }
                faces[index].isFixedWidth = !isOfPictures && (face.isFixedWidth || described?.isFixedWidth == true)
            }
        }
        return faces
    }
}
