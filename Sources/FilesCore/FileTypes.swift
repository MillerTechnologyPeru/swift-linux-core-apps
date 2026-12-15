//
//  FileTypes.swift
//  CoreApps
//

import Foundation

/// The types files have, such as `image/jpeg`, from the shared MIME-info
/// database: what a file's name says, and which types are kinds of others.
public struct FileTypes: Sendable {

    /// A folder's type.
    public static let folder = "inode/directory"

    /// What's known of a file with no better type.
    public static let unknown = "application/octet-stream"

    /// Every type in the database, for what matches `image/*`.
    private let byExtension: [String: String]

    private struct Pattern: Sendable {
        let glob: String
        let type: String
        let weight: Int
    }

    /// The patterns that aren't only an extension.
    private let patterns: [Pattern]

    private let parents: [String: [String]]

    /// The database in the session's data folders.
    public static let installed = FileTypes(folders: Applications.dataFolders().map { $0.appendingPathComponent("mime", isDirectory: true) })

    /// - Parameter folders: The `mime` folders, most important first.
    public init(folders: [URL]) {
        var extensions: [String: (type: String, weight: Int)] = [:]
        var patterns: [Pattern] = []
        var parents: [String: [String]] = [:]
        for (type, names) in Self.common {
            for name in names { extensions[name] = (type, 0) }
        }
        for folder in folders {
            func lines(_ name: String) -> [Substring] {
                (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8))?
                    .split(separator: "\n").filter { !$0.hasPrefix("#") } ?? []
            }
            // Each line is a weight, a type, a pattern, and maybe flags.
            for line in lines("globs2") {
                let fields = line.split(separator: ":", omittingEmptySubsequences: false)
                guard fields.count >= 3, let weight = Int(fields[0]) else { continue }
                let type = String(fields[1]), glob = String(fields[2])
                let ending = glob.dropFirst(2)
                if glob.hasPrefix("*."), !ending.contains(where: { "*?[".contains($0) }) {
                    let key = ending.lowercased()
                    // Between two, the heavier; of the same weight, the
                    // first, so the more important folder's.
                    if let known = extensions[key], known.weight >= weight { continue }
                    extensions[key] = (type, weight)
                } else {
                    patterns.append(Pattern(glob: glob, type: type, weight: weight))
                }
            }
            for line in lines("subclasses") {
                let fields = line.split(separator: " ")
                guard fields.count == 2 else { continue }
                parents[String(fields[0]), default: []].append(String(fields[1]))
            }
        }
        byExtension = extensions.mapValues(\.type)
        self.patterns = patterns.sorted { ($0.weight, $0.glob.count) > ($1.weight, $1.glob.count) }
        self.parents = parents
    }

    /// The type of a file by its name, or nil when its name doesn't say.
    public func type(named name: String) -> String? {
        // The longest ending known: "a.tar.gz" before "gz".
        var rest = Substring(name.lowercased())
        if let pattern = patterns.first(where: { fnmatch($0.glob, name, 0) == 0 }), pattern.weight > 50 {
            return pattern.type
        }
        while let dot = rest.firstIndex(of: ".") {
            rest = rest[rest.index(after: dot)...]
            if let type = byExtension[String(rest)] { return type }
        }
        return patterns.first { fnmatch($0.glob, name, 0) == 0 }?.type
    }

    /// The type of a file or folder. One whose name doesn't say is text
    /// when what it starts with reads as text.
    public func type(of file: URL) -> String {
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), isFolder.boolValue {
            return Self.folder
        }
        if let type = type(named: file.lastPathComponent) { return type }
        guard let handle = try? FileHandle(forReadingFrom: file) else { return Self.unknown }
        defer { try? handle.close() }
        let start = (try? handle.read(upToCount: 1024)) ?? Data()
        return Self.isText(start) ? "text/plain" : Self.unknown
    }

    static func isText(_ data: Data) -> Bool {
        guard !data.contains(0) else { return false }
        // What was read may end within a character.
        for dropped in 0 ..< min(4, data.count + 1) where String(data: data.dropLast(dropped), encoding: .utf8) != nil {
            return true
        }
        return false
    }

    /// The types a type is a kind of, nearest first: `application/json`
    /// is JavaScript, and that's text. Not `application/octet-stream`,
    /// which everything is.
    public func ancestors(of type: String) -> [String] {
        var found: [String] = []
        var waiting = [type]
        while !waiting.isEmpty {
            let type = waiting.removeFirst()
            var next = parents[type] ?? []
            if next.isEmpty, type.hasPrefix("text/"), type != "text/plain" { next = ["text/plain"] }
            for parent in next where !found.contains(parent) && parent != Self.unknown {
                found.append(parent)
                waiting.append(parent)
            }
        }
        return found
    }

    /// The commonest, for a system without the database.
    private static let common: [String: [String]] = [
        "text/plain": ["txt", "log", "conf"], "text/markdown": ["md"], "text/html": ["html", "htm"],
        "text/csv": ["csv"], "text/calendar": ["ics"], "text/vcard": ["vcf"],
        "application/pdf": ["pdf"], "application/json": ["json"], "application/zip": ["zip"],
        "image/png": ["png"], "image/jpeg": ["jpg", "jpeg"], "image/gif": ["gif"], "image/svg+xml": ["svg"],
        "image/webp": ["webp"], "image/tiff": ["tif", "tiff"], "image/heif": ["heic", "heif"],
        "audio/mpeg": ["mp3"], "audio/flac": ["flac"], "audio/ogg": ["ogg"], "audio/mp4": ["m4a"], "audio/x-wav": ["wav"],
        "video/mp4": ["mp4"], "video/x-matroska": ["mkv"], "video/webm": ["webm"], "video/quicktime": ["mov"],
        "font/ttf": ["ttf"], "font/otf": ["otf"],
    ]
}
