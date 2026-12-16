//
//  FontConfigLibrary.swift
//  CoreApps
//

// Only in the Native flavor, as fontconfig is a library of the system's that
// a guest, and the static SDK the guest flavor is built with, don't have.
#if os(Linux) && Native

import FilesCore
import FontConfig
import Foundation

/// The fonts fontconfig knows of.
public struct FontConfigLibrary: FontLibrary {

    public let userFonts: UserFonts

    public init(userFonts: UserFonts = .home()) {
        self.userFonts = userFonts
    }

    /// What's asked of fontconfig for each face.
    private static let keys: [FontConfig.Pattern.Key] = [
        .family, .familyLanguage, .style, .styleLanguage, .fullName, .fullNameLanguage, .postScriptName,
        .file, .index, .weight, .width, .slant, .fontFormat, .variable, .namedInstance, .outline, .spacing,
        .languages,
    ]

    public func faces() -> [FontFace] {
        faces(FontConfiguration.current.fonts(keys: Self.keys)) { file in
            userFonts.contains(file) ? .user : .system
        }
    }

    public func faces(in file: URL) -> [FontFace] {
        faces(FontConfiguration.faces(inFile: file.path)) { file in
            userFonts.contains(file) ? .user : .file
        }
    }

    public func reload() {
        FontConfiguration.reload()
    }

    public func changes() -> AsyncStream<Void> {
        let folders = userFonts.folders + ["/usr/share/fonts", "/usr/local/share/fonts"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watcher = FolderWatcher(folders: folders) {
                FontConfiguration.reload()
                continuation.yield()
            }
            // The watcher watches for as long as it's kept.
            continuation.onTermination = { _ in _ = watcher }
        }
    }

    /// The faces of fontconfig's patterns, without the bitmap fonts, which
    /// Cacao can't draw.
    private func faces(_ patterns: [FontConfig.Pattern], location: (URL) -> FontFace.Location) -> [FontFace] {
        let patterns = patterns.filter { $0.isOutline != false }
        // A variable font is listed once as a whole and once for each of its
        // named instances. The whole is kept only where there are none.
        let instanced = Set(patterns.filter { $0.isNamedInstance == true }.compactMap(Self.font))
        // The instance that is the font as it stands isn't said to be one.
        let variable = instanced.union(patterns.filter { $0.isVariable == true }.compactMap(Self.font))
        // Many faces share a file.
        var locations: [URL: FontFace.Location] = [:]
        let faces: [FontFace] = patterns.compactMap { pattern in
            guard let font = Self.font(of: pattern), let family = Self.name(pattern, .family, .familyLanguage) else {
                return nil
            }
            if pattern.isVariable == true, instanced.contains(font) { return nil }
            let file = URL(fileURLWithPath: font.file)
            let place = locations[file] ?? location(file)
            locations[file] = place
            return FontFace(
                id: FontFace.ID(file: file, index: Int(pattern.index ?? 0)),
                family: family,
                style: Self.name(pattern, .style, .styleLanguage) ?? "Regular",
                fullName: Self.name(pattern, .fullName, .fullNameLanguage),
                postScriptName: pattern.postScriptName,
                weight: FontWeightScale.openType(fontconfig: pattern.double(for: .weight) ?? 80),
                width: Int((pattern.double(for: .width) ?? 100).rounded()),
                slant: Self.slant(pattern.integer(for: .slant)),
                format: pattern.fontFormat,
                isVariable: variable.contains(font),
                isFixedWidth: Self.isFixedWidth(spacing: pattern.integer(for: .spacing)),
                languages: pattern.languages(),
                location: place
            )
        }
        return faces.describedByFiles()
    }

    /// The font a pattern is of, whichever of its instances.
    private struct Font: Hashable {
        var file: String
        var index: Int32
    }

    private static func font(of pattern: FontConfig.Pattern) -> Font? {
        pattern.file.map { Font(file: $0, index: (pattern.index ?? 0) & 0xFFFF) }
    }

    /// A name in English where the font has it, and otherwise its first.
    private static func name(
        _ pattern: FontConfig.Pattern,
        _ key: FontConfig.Pattern.Key,
        _ languageKey: FontConfig.Pattern.Key
    ) -> String? {
        let names = pattern.strings(for: key)
        if let english = pattern.strings(for: languageKey).firstIndex(of: "en"), names.indices.contains(english) {
            return names[english]
        }
        return names.first
    }

    /// Whether fontconfig's spacing is that of a terminal's font. Dual is,
    /// where Chinese characters are as wide as two letters.
    static func isFixedWidth(spacing: Int32?) -> Bool {
        (spacing ?? 0) >= 90
    }

    private static func slant(_ value: Int32?) -> FontFace.Slant {
        switch value {
        case 100?: .italic
        case 110?: .oblique
        default: .upright
        }
    }
}

private extension FontConfig.Pattern.Key {

    static let spacing = FontConfig.Pattern.Key(rawValue: "spacing")

    /// The languages of the names, in the order of the names.
    static let familyLanguage = FontConfig.Pattern.Key(rawValue: "familylang")
    static let styleLanguage = FontConfig.Pattern.Key(rawValue: "stylelang")
    static let fullNameLanguage = FontConfig.Pattern.Key(rawValue: "fullnamelang")
}

#endif
