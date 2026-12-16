//
//  FontFace.swift
//  CoreApps
//

import Foundation

/// One face of a font file: Bold Italic of a family, say. A collection
/// (`.ttc`) has several in one file, and a variable font one for each of the
/// instances it names.
public struct FontFace: Hashable, Sendable, Identifiable {

    /// A face's file and its place there, which is all that tells one face
    /// from another: names can be shared.
    public struct ID: Hashable, Sendable {

        public var file: URL

        /// The face's index in the file, as the platform counts: what
        /// Cacao's `Font.custom(file:index:size:)` takes. On Linux it's
        /// fontconfig's, with a variable font's instance in the upper 16
        /// bits; on macOS it's the place among Core Text's descriptors.
        public var index: Int

        public init(file: URL, index: Int = 0) {
            self.file = file
            self.index = index
        }
    }

    /// Where a face's file is, and so what can be done with it.
    public enum Location: Hashable, Sendable {
        /// In the user's own font folder: it can be removed.
        case user
        /// Installed for everyone, and not the user's to remove.
        case system
        /// A file that isn't installed in the user's font folder.
        case file
    }

    /// How a face leans.
    public enum Slant: Int, Hashable, Sendable, Comparable {
        case upright
        case italic
        /// Slanted from the upright letters, rather than drawn as an italic.
        case oblique

        public static func < (lhs: Slant, rhs: Slant) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public var id: ID

    public var family: String

    /// The face's name in its family, such as "Bold Italic".
    public var style: String

    /// The face's whole name, such as "DejaVu Sans Bold".
    public var fullName: String

    /// The name programs know the face by, such as "DejaVuSans-Bold", where
    /// it has one.
    public var postScriptName: String?

    /// The OpenType weight class, from 100 to 1000: 400 is regular, 700 bold.
    public var weight: Int

    /// The width as a percentage of the normal width.
    public var width: Int

    public var slant: Slant

    /// The kind of font, such as "TrueType" or "OpenType".
    public var format: String?

    /// Whether the face comes from a variable font.
    public var isVariable: Bool

    /// What the face looks like, where its file or its name says.
    public var category: FontCategory?

    /// Whether the characters are all as wide, as in a terminal.
    public var isFixedWidth: Bool

    /// The languages the face can write, as tags such as `en` and `zh-tw`.
    public var languages: [String]

    public var location: Location

    public init(
        id: ID,
        family: String,
        style: String = "Regular",
        fullName: String? = nil,
        postScriptName: String? = nil,
        weight: Int = 400,
        width: Int = 100,
        slant: Slant = .upright,
        format: String? = nil,
        isVariable: Bool = false,
        category: FontCategory? = nil,
        isFixedWidth: Bool = false,
        languages: [String] = [],
        location: Location = .system
    ) {
        self.id = id
        self.family = family
        self.style = style
        self.fullName = fullName ?? "\(family) \(style)"
        self.postScriptName = postScriptName
        self.weight = weight
        self.width = width
        self.slant = slant
        self.format = format
        self.isVariable = isVariable
        self.category = category
        self.isFixedWidth = isFixedWidth
        self.languages = languages
        self.location = location
    }

    public var file: URL { id.file }
}

extension FontFace {

    /// Whether a face comes before another in its family: the normal width
    /// first and then the narrowest, light before bold, upright before
    /// italic.
    static func inFamilyOrder(_ lhs: FontFace, _ rhs: FontFace) -> Bool {
        if lhs.width != rhs.width {
            if lhs.width == 100 { return true }
            if rhs.width == 100 { return false }
            return lhs.width < rhs.width
        }
        if lhs.weight != rhs.weight { return lhs.weight < rhs.weight }
        if lhs.slant != rhs.slant { return lhs.slant < rhs.slant }
        if lhs.style != rhs.style { return lhs.style < rhs.style }
        // The same face twice, in two files: in an order that stays put.
        if lhs.file != rhs.file { return lhs.file.path < rhs.file.path }
        return lhs.id.index < rhs.id.index
    }
}
