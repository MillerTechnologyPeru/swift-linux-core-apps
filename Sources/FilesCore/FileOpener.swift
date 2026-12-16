//
//  FileOpener.swift
//  CoreApps
//

import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// Handing files to other programs: the one that opens a kind of file, a
/// terminal, the archivers.
public enum FileOpener {

    /// Where a program is, among the folders programs are looked for in.
    public static func find(_ program: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let path = environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
        for folder in path.split(separator: ":") {
            let url = URL(fileURLWithPath: String(folder), isDirectory: true).appendingPathComponent(program)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }

    #if os(macOS) || os(Linux)

    /// Runs a program, waiting for it if asked.
    ///
    /// - Parameter progress: Stops a program that's waited for when it's
    ///   cancelled.
    /// - Returns: What it exited with, or 0 for one not waited for.
    @discardableResult
    static func run(
        _ program: URL, _ arguments: [String], in folder: URL? = nil, waits: Bool = false, progress: FileProgress? = nil
    ) throws -> Int32 {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard waits else {
            try process.run()
            return 0
        }
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        while ended.wait(timeout: .now() + 0.1) == .timedOut {
            guard progress?.isCancelled == true else { continue }
            // It may have inherited other signals blocked.
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            ended.wait()
            throw CancellationError()
        }
        return process.terminationStatus
    }

    #endif

    /// Whether files can be opened in other programs here.
    public static var canOpen: Bool {
        #if os(macOS) || os(Linux)
        true
        #else
        false
        #endif
    }

    /// Opens a file with the app chosen for its kind, or starts the app an
    /// app's bundle is.
    public static func open(_ file: URL) throws {
        #if os(Linux)
        if let app = AppBundle(url: file) {
            try app.launch()
            return
        }
        #endif
        #if os(macOS)
        try run(URL(fileURLWithPath: "/usr/bin/open"), [file.path])
        #elseif os(Linux)
        if let app = DefaultApps.current().app(opening: file) {
            try Applications.launch(app, opening: [file])
            return
        }
        // It may know of another way, as by a browser it finds.
        guard let opener = find("xdg-open") else {
            throw FileOperations.Failure.unsupported("No app here opens “\(file.lastPathComponent)”.")
        }
        try run(opener, [file.path])
        #else
        throw FileOperations.Failure.unsupported("Files can't be opened in other apps here.")
        #endif
    }

    /// The terminals looked for, in order of preference.
    static let terminals = ["x-terminal-emulator", "kgx", "gnome-terminal", "ptyxis", "konsole", "foot", "alacritty", "xterm"]

    /// Whether a terminal can be opened here.
    public static var canOpenTerminal: Bool {
        #if os(macOS)
        true
        #elseif os(Linux)
        terminals.contains { find($0) != nil }
        #else
        false
        #endif
    }

    /// Opens a terminal in a folder.
    public static func openTerminal(in folder: URL) throws {
        #if os(macOS)
        try run(URL(fileURLWithPath: "/usr/bin/open"), ["-a", "Terminal", folder.path])
        #elseif os(Linux)
        guard let terminal = terminals.lazy.compactMap({ find($0) }).first else {
            throw FileOperations.Failure.unsupported("No terminal was found.")
        }
        try run(terminal, [], in: folder)
        #else
        throw FileOperations.Failure.unsupported("There is no terminal here.")
        #endif
    }
}

/// Packing items into an archive, and unpacking one, with the system's
/// `tar` and `unzip`.
public enum Archive {

    /// Whether a file is an archive that can be unpacked here.
    public static func canExtract(_ file: URL) -> Bool {
        #if os(macOS) || os(Linux)
        let name = file.lastPathComponent.lowercased()
        if name.hasSuffix(".zip") {
            return FileOpener.find("unzip") != nil || FileOpener.find("bsdtar") != nil
        }
        let suffixes = [".tar", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tbz2", ".tar.zst"]
        return suffixes.contains { name.hasSuffix($0) } && FileOpener.find("tar") != nil
        #else
        false
        #endif
    }

    public static var canCompress: Bool {
        #if os(macOS) || os(Linux)
        FileOpener.find("tar") != nil
        #else
        false
        #endif
    }

    /// An archive's name without its extensions: "photos" for
    /// "photos.tar.gz".
    static func stem(of name: String) -> String {
        let lower = name.lowercased()
        for suffix in [".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst", ".tgz", ".txz", ".tbz2", ".tar", ".zip"] where lower.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }

    /// Unpacks an archive into a new folder beside it, named after it once
    /// everything is in it.
    ///
    /// - Returns: The folder.
    @discardableResult
    public static func extract(_ archive: URL, progress: FileProgress? = nil) throws -> URL {
        #if os(macOS) || os(Linux)
        progress?.begin(archive.lastPathComponent)
        let parent = archive.deletingLastPathComponent()
        let stem = FileName.cleaned(stem(of: archive.lastPathComponent))
        if let problem = FileName.problem(with: stem) { throw problem }
        let partial = FileOperations.passingName(in: parent)
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: false)
        do {
            let status: Int32
            if archive.lastPathComponent.lowercased().hasSuffix(".zip"), let unzip = FileOpener.find("unzip") {
                status = try FileOpener.run(unzip, ["-q", archive.path, "-d", partial.path], waits: true, progress: progress)
            } else if let tar = FileOpener.find(archive.lastPathComponent.lowercased().hasSuffix(".zip") ? "bsdtar" : "tar") {
                status = try FileOpener.run(tar, ["-xf", archive.path, "-C", partial.path], waits: true, progress: progress)
            } else {
                status = 127
            }
            guard status == 0 else {
                throw FileOperations.Failure.unsupported("“\(archive.lastPathComponent)” couldn't be unpacked.")
            }
            let name = FileName.unique(stem, among: FileOperations.names(in: parent))
            let folder = parent.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.moveItem(at: partial, to: folder)
            return folder
        } catch {
            TreeCopy.discard(partial)
            throw error
        }
        #else
        throw FileOperations.Failure.unsupported("Archives can't be unpacked here.")
        #endif
    }

    /// The folder items are packed from, and each item's path in it: the
    /// folder they're in, or the nearest that holds all of theirs. Items
    /// inside another of them go with it.
    static func layout(of items: [URL]) -> (folder: URL, paths: [String]) {
        let items = items.map(\.standardizedFileURL)
        let outermost = items.filter { item in
            !items.contains { $0 != item && item.path.hasPrefix($0.path + "/") }
        }
        var common = outermost.first?.deletingLastPathComponent().pathComponents ?? ["/"]
        for item in outermost.dropFirst() {
            let folder = item.deletingLastPathComponent().pathComponents
            common = zip(common, folder).prefix { $0.0 == $0.1 }.map(\.0)
        }
        let folder = NSString.path(withComponents: common)
        return (URL(fileURLWithPath: folder, isDirectory: true), outermost.map {
            $0.pathComponents.dropFirst(common.count).joined(separator: "/")
        })
    }

    /// Packs items into a `.tar.gz` beside the first of them, which gets
    /// its name once it's whole.
    ///
    /// - Parameter name: The archive's name without an extension; one
    ///   item's own name if left out, else "Archive".
    /// - Returns: The archive.
    @discardableResult
    public static func compress(_ items: [URL], named name: String? = nil, progress: FileProgress? = nil) throws -> URL {
        #if os(macOS) || os(Linux)
        guard let first = items.first, let tar = FileOpener.find("tar") else {
            throw FileOperations.Failure.unsupported("Archives can't be made here.")
        }
        let parent = first.deletingLastPathComponent()
        let stem = name ?? (items.count == 1 ? first.lastPathComponent : "Archive")
        let partial = FileOperations.passingName(in: parent)
        let (folder, paths) = layout(of: items)
        do {
            let status = try FileOpener.run(
                tar, ["-czf", partial.path, "-C", folder.path, "--"] + paths, waits: true, progress: progress
            )
            guard status == 0 else {
                throw FileOperations.Failure.unsupported("The archive couldn't be made.")
            }
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
        // The number goes before the whole extension: "Photos 2.tar.gz".
        let taken = FileOperations.names(in: parent)
        var unique = stem + ".tar.gz", number = 2
        while taken.contains(unique) {
            unique = "\(stem) \(number).tar.gz"
            number += 1
        }
        let archive = parent.appendingPathComponent(unique)
        try FileManager.default.moveItem(at: partial, to: archive)
        return archive
        #else
        throw FileOperations.Failure.unsupported("Archives can't be made here.")
        #endif
    }
}
