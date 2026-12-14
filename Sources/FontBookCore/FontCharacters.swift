//
//  FontCharacters.swift
//  CoreApps
//

/// The characters a font has that can be looked at, in order.
public struct FontCharacters: Hashable, Sendable {

    public let scalars: [Unicode.Scalar]

    /// - Parameter ranges: The characters the font has glyphs for, as its
    ///   file lists them, with the controls and spaces there are among them.
    public init(_ ranges: [ClosedRange<UInt32>]) {
        scalars = ranges.joined().compactMap(Unicode.Scalar.init).filter(Self.isVisible)
    }

    private static func isVisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        // Private use is where symbol fonts have their symbols.
        case .control, .format, .surrogate, .unassigned, .spaceSeparator, .lineSeparator, .paragraphSeparator: false
        default: true
        }
    }

    /// A character's number, as Unicode writes it: "U+0041".
    public static func code(of scalar: Unicode.Scalar) -> String {
        let digits = String(scalar.value, radix: 16, uppercase: true)
        return "U+" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits
    }
}

/// The text a font is shown with.
public enum SampleText {

    /// Every letter of the English alphabet.
    public static let pangram = "The quick brown fox jumps over the lazy dog"

    /// A font's text: the one it has of its own, then the pangram where it
    /// has the letters, and otherwise its first characters.
    public static func text(own: String?, characters: FontCharacters) -> String {
        if let own { return own }
        let scalars = Set(characters.scalars)
        if scalars.isEmpty || pangram.unicodeScalars.allSatisfy({ $0 == " " || scalars.contains($0) }) {
            return pangram
        }
        // Letters of the font's own script say more than its punctuation.
        let letters = characters.scalars.filter(isLetter)
        var text = String.UnicodeScalarView()
        text.append(contentsOf: (letters.isEmpty ? characters.scalars : letters).prefix(24))
        return String(text)
    }

    /// Whether a character is a letter on its own, rather than a mark on one.
    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .otherLetter: true
        default: false
        }
    }

    /// A letter or two to show a font with in little space, from a language
    /// it can write. None where it isn't known to write any of these, as
    /// with a font of symbols.
    public static func initials(languages: [String]) -> String? {
        let codes = Set(languages.map { $0.lowercased().prefix { $0 != "-" && $0 != "_" } })
        return initials.first { codes.contains($0.language) }?.text
    }

    /// Letters that need no shaping to stand alone, by language.
    private static let initials: [(language: Substring, text: String)] = [
        ("en", "Ag"), ("el", "Αγ"), ("ru", "Аж"), ("ja", "あ"), ("ko", "한"), ("zh", "永"),
        ("ar", "ع"), ("fa", "ع"), ("ur", "ع"), ("he", "א"), ("hy", "Աբ"), ("ka", "აბ"),
        ("hi", "अ"), ("mr", "अ"), ("bn", "অ"), ("pa", "ਅ"), ("gu", "અ"), ("or", "ଅ"), ("ta", "அ"),
        ("te", "అ"), ("kn", "ಅ"), ("ml", "അ"), ("si", "අ"), ("th", "ก"), ("lo", "ກ"), ("km", "ក"),
        ("my", "က"), ("bo", "ཀ"), ("am", "አ"),
    ]

    /// Whether text is in a script whose letters join, reorder or stack, or
    /// that's written from right to left, so it's only right when it's laid
    /// out by a shaper.
    public static func needsShaping(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            // Hebrew, Arabic, Syriac, Thaana, N'Ko.
            case 0x0590 ... 0x08FF,
                 // The scripts of India and Sri Lanka, Thai, Lao, Tibetan
                 // and Myanmar.
                 0x0900 ... 0x109F,
                 // Khmer and Mongolian.
                 0x1780 ... 0x18AF,
                 // Arabic's and Hebrew's presentation forms.
                 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFC:
                true
            default:
                false
            }
        }
    }
}
