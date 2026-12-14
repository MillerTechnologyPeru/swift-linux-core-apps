//
//  FontLibrary.swift
//  CoreApps
//

import Foundation
import FilesCore

/// The fonts of the computer, as the platform's font system knows them.
///
/// Its calls read files and wait for them, so they're for calling off the
/// main actor.
public protocol FontLibrary: Sendable {

    /// Where the user's own fonts are.
    var userFonts: UserFonts { get }

    /// Every face installed, in no order.
    func faces() -> [FontFace]

    /// The faces in a font file, which needn't be installed: none where the
    /// file can't be read as a font.
    func faces(in file: URL) -> [FontFace]

    /// Has the font system look again at the fonts there are, once some were
    /// installed or removed.
    func reload()

    /// A value each time fonts are installed or removed, by this program or
    /// by another, once `faces()` has them.
    func changes() -> AsyncStream<Void>
}

/// Why a font couldn't be installed or removed.
public enum FontLibraryError: Error, Hashable, Sendable {

    /// The file isn't a font the platform can read.
    case notAFont(String)

    /// The font isn't one of the user's own, and so isn't theirs to remove.
    case notTheUsers(String)
}

extension FontLibraryError: LocalizedError {

    public var errorDescription: String? {
        switch self {
        case let .notAFont(name): "“\(name)” isn't a font that can be read."
        case let .notTheUsers(name): "“\(name)” isn't one of your own fonts, so it can't be removed."
        }
    }
}

extension FontLibrary {

    /// Installs font files for the user: all of them, or none where one
    /// can't be.
    ///
    /// - Returns: The installed files, in the order of those given. Files
    ///   already installed for the user are there as they were.
    @discardableResult
    public func install(_ files: [URL]) throws -> [URL] {
        for file in files where faces(in: file).isEmpty {
            throw FontLibraryError.notAFont(file.lastPathComponent)
        }
        var installed: [(file: URL, isNew: Bool)] = []
        do {
            for file in files {
                installed.append(try userFonts.install(file))
            }
        } catch {
            for item in installed where item.isNew {
                try? FileManager.default.removeItem(at: item.file)
            }
            throw error
        }
        if installed.contains(where: \.isNew) { reload() }
        return installed.map(\.file)
    }

    /// Moves a font file of the user's to the trash, with every face in it.
    ///
    /// - Returns: The change, for undoing.
    @discardableResult
    public func remove(_ file: URL) throws -> FileChange {
        let change = try userFonts.remove(file)
        reload()
        return change
    }

    /// The installed faces that some others would duplicate, having the same
    /// PostScript name in another file: programs would find either.
    ///
    /// - Parameters:
    ///   - faces: The faces of a file that may be installed.
    ///   - installed: The faces there are.
    public func duplicates(of faces: [FontFace], among installed: [FontFace]) -> [FontFace] {
        let names = Set(faces.compactMap(\.postScriptName))
        let files = Set(faces.map(\.file.standardizedFileURL))
        return installed.filter { face in
            guard let name = face.postScriptName else { return false }
            return names.contains(name) && !files.contains(face.file.standardizedFileURL)
        }
    }
}

/// The platform's font library: Core Text's on macOS and fontconfig's on
/// Linux. There's none on iOS, nor for a guest.
public func systemFontLibrary() -> (any FontLibrary)? {
    #if os(macOS)
    CoreTextLibrary()
    #elseif os(Linux) && Native
    FontConfigLibrary()
    #else
    nil
    #endif
}
