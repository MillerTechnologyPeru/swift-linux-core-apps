//
//  UserFonts.swift
//  CoreApps
//

import Foundation
import FilesCore

/// The folders of the user's own fonts, where fonts are installed and from
/// where they're removed. Nothing here touches the fonts of the system.
public struct UserFonts: Sendable {

    /// The folders, which needn't exist yet. Fonts are installed in the
    /// first.
    public var folders: [URL]

    /// Moves a file to the trash.
    private var moveToTrash: @Sendable (URL) throws -> FileChange

    public init(
        folders: [URL],
        moveToTrash: @escaping @Sendable (URL) throws -> FileChange = { try FileOperations.moveToTrash([$0]) }
    ) {
        precondition(!folders.isEmpty, "Fonts need a folder to be installed in")
        self.folders = folders
        self.moveToTrash = moveToTrash
    }

    /// The platform's: `~/Library/Fonts` on macOS, and elsewhere `fonts` in
    /// `$XDG_DATA_HOME`, with the older `~/.fonts`.
    ///
    /// `~` is `$HOME` there, as it is to fontconfig, even where that isn't
    /// the home the user's account has.
    public static func home(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    ) -> UserFonts {
        #if os(macOS)
        return UserFonts(folders: [homeDirectory.appendingPathComponent("Library/Fonts", isDirectory: true)])
        #else
        let homeDirectory = environment["HOME"].flatMap { path in
            path.hasPrefix("/") ? URL(fileURLWithPath: path, isDirectory: true) : nil
        } ?? homeDirectory
        let data: URL
        if let path = environment["XDG_DATA_HOME"], path.hasPrefix("/") {
            data = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            data = homeDirectory.appendingPathComponent(".local/share", isDirectory: true)
        }
        return UserFonts(folders: [
            data.appendingPathComponent("fonts", isDirectory: true),
            homeDirectory.appendingPathComponent(".fonts", isDirectory: true),
        ])
        #endif
    }

    /// Whether a file is in one of the folders, or in a folder there.
    public func contains(_ file: URL) -> Bool {
        let paths = Set([file.standardizedFileURL.path, Self.resolved(file).path])
        return folders.contains { folder in
            [folder.standardizedFileURL.path, Self.resolved(folder).path].contains { folder in
                let prefix = folder.hasSuffix("/") ? folder : folder + "/"
                return paths.contains { $0.hasPrefix(prefix) }
            }
        }
    }

    /// Copies a file into the first folder.
    ///
    /// A file already there isn't copied again, and one that shares another's
    /// name gets a number after its own.
    ///
    /// - Returns: The installed file, and whether it's new.
    func install(_ file: URL) throws -> (file: URL, isNew: Bool) {
        if contains(file) { return (file, false) }
        let manager = FileManager.default
        let folder = folders[0]
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        // The file itself, where this is a link to it.
        let source = Self.resolved(file)
        let same = folder.appendingPathComponent(file.lastPathComponent)
        if manager.contentsEqual(atPath: source.path, andPath: same.path) { return (same, false) }
        let taken = Set(try manager.contentsOfDirectory(atPath: folder.path))
        let destination = folder.appendingPathComponent(FileName.unique(file.lastPathComponent, among: taken))
        // Copied under a name font systems skip, so that none reads half a
        // font.
        let partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        do {
            try manager.copyItem(at: source, to: partial)
            try manager.moveItem(at: partial, to: destination)
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
        return (destination, true)
    }

    /// Moves a font file of the user's to the trash.
    func remove(_ file: URL) throws -> FileChange {
        guard contains(file) else {
            throw FontLibraryError.notTheUsers(file.lastPathComponent)
        }
        return try moveToTrash(file)
    }

    private static func resolved(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }
}
