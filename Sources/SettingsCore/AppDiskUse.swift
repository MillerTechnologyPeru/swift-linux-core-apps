//
//  AppDiskUse.swift
//  CoreApps
//

import FilesCore
import Foundation

/// What an app takes up: itself, what it keeps, and what it can make
/// again. Known for apps whose folders say whose they are, which are
/// Flatpak's and the runtime's; a package's files are all over the system.
public struct AppDiskUse: Hashable, Sendable {

    public var app: Int64

    public var data: Int64

    public var cache: Int64

    /// Where they are.
    struct Folders: Equatable {

        var app: [URL]

        var data: [URL]

        var cache: [URL]
    }

    static func folders(for app: Application, environment: [String: String] = ProcessInfo.processInfo.environment) -> Folders? {
        let home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory(), isDirectory: true)
        func base(_ variable: String, _ fallback: String) -> URL {
            if let path = environment[variable], path.hasPrefix("/") { return URL(fileURLWithPath: path, isDirectory: true) }
            return home.appendingPathComponent(fallback, isDirectory: true)
        }
        let userData = base("XDG_DATA_HOME", ".local/share")
        switch app.source {
        case .flatpak:
            let id = app.id
            let folder = home.appendingPathComponent(".var/app/\(id)", isDirectory: true)
            let roots = [URL(fileURLWithPath: "/var/lib/flatpak", isDirectory: true), userData.appendingPathComponent("flatpak", isDirectory: true)]
            return Folders(
                app: roots.map { $0.appendingPathComponent("app/\(id)", isDirectory: true) },
                data: ["data", "config"].map { folder.appendingPathComponent($0, isDirectory: true) },
                cache: [folder.appendingPathComponent("cache", isDirectory: true)]
            )
        case .appRuntime:
            return Folders(
                app: ["/var/lib/linux-app", "/usr/lib/linux-app"].map { URL(fileURLWithPath: "\($0)/\(app.id).app", isDirectory: true) },
                data: [userData.appendingPathComponent(app.id, isDirectory: true)],
                cache: [base("XDG_CACHE_HOME", ".cache").appendingPathComponent(app.id, isDirectory: true)]
            )
        case .system, .user:
            return nil
        }
    }

    /// Adds up an app's files. Nil for one whose files aren't known.
    public static func measure(_ app: Application) -> AppDiskUse? {
        guard let folders = folders(for: app) else { return nil }
        return AppDiskUse(
            app: folders.app.map(size).reduce(0, +), data: folders.data.map(size).reduce(0, +), cache: folders.cache.map(size).reduce(0, +)
        )
    }

    /// Deletes what an app can make again: what's in its cache folder.
    public static func clearCache(of app: Application, environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        for folder in folders(for: app, environment: environment)?.cache ?? [] {
            for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                try FileManager.default.removeItem(at: item)
            }
        }
    }

    static func size(_ folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}
