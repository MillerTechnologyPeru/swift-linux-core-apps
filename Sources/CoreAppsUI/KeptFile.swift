//
//  KeptFile.swift
//  CoreApps
//

// A guest keeps things in its host's defaults.
#if Native || Apple

import Foundation

/// Small files an app keeps between runs, such as how it was set up: in
/// `$XDG_DATA_HOME` (`~/.local/share`) on Cacao, as Linux's Foundation
/// doesn't write its defaults out before a program ends, and in the support
/// folder on Apple's systems.
public enum KeptFile {

    /// Where an app's file is.
    public static func url(_ name: String, of app: String) -> URL {
        let data: URL
        #if Apple
        data = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #else
        if let path = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], path.hasPrefix("/") {
            data = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            data = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share", isDirectory: true)
        }
        #endif
        return data.appendingPathComponent(app, isDirectory: true).appendingPathComponent(name)
    }

    public static func read(_ name: String, of app: String) -> Data? {
        try? Data(contentsOf: url(name, of: app))
    }

    /// Writes what's only for convenience: it's not worth a word if it
    /// can't be kept.
    public static func write(_ data: Data, to name: String, of app: String) {
        let file = url(name, of: app)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Settings kept as JSON, or `nil` before there are any.
    public static func settings<Settings: Decodable>(_ type: Settings.Type, of app: String) -> Settings? {
        read("settings.json", of: app).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    public static func keep(_ settings: some Encodable, of app: String) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        write(data, to: "settings.json", of: app)
    }
}

#endif
