//
//  FontDetails.swift
//  CoreApps
//

import Foundation

/// What a face's file says of it, read once for showing.
public struct FontDetails: Hashable, Sendable {

    public var version: String?
    public var designer: String?
    public var manufacturer: String?
    public var copyright: String?
    public var trademark: String?
    public var description: String?
    public var license: String?
    public var licenseURL: URL?
    public var designerURL: URL?
    public var embedding: OpenTypeFace.Embedding?

    /// The axes of a variable font that its maker has shown.
    public var axes: [OpenTypeFace.Axis] = []

    public var characters = FontCharacters([])

    /// The text to show the face with.
    public var sampleText = SampleText.pangram

    /// Reads a face's file. A kind of font that isn't read, such as Type 1,
    /// has no details.
    public init(of face: FontFace) {
        guard let font = OpenTypeFile(contentsOf: face.file)?.face(for: face) else { return }
        version = font.name(.version)
        designer = font.name(.designer)
        manufacturer = font.name(.manufacturer)
        copyright = font.name(.copyright)
        trademark = font.name(.trademark)
        description = font.name(.description)
        license = font.name(.license)
        licenseURL = Self.webURL(font.name(.licenseURL))
        designerURL = Self.webURL(font.name(.designerURL))
        embedding = font.embedding
        axes = font.axes.filter { !$0.isHidden }
        characters = FontCharacters(font.characterRanges)
        sampleText = SampleText.text(own: font.name(.sampleText), characters: characters)
    }

    /// An address to open in a browser. The font's maker wrote it, so it's
    /// only taken where it's a web page's.
    static func webURL(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text.contains("://") ? text : "https://" + text),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.contains(".") == true else { return nil }
        return url
    }
}
