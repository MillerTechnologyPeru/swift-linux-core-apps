//
//  PlaybackMemory.swift
//  CoreApps
//

// A guest's files are lent to it by its host, and have no lasting path.
#if Native || Apple

import Foundation
import VideosCore

/// Where videos were left, kept between runs: a file in
/// `$XDG_DATA_HOME/videos` (`~/.local/share/videos`) on Cacao, and in the
/// app's support folder on Apple's systems.
enum PlaybackMemory {

    static func position(for path: String) -> Double? {
        read().position(for: key(path))
    }

    static func note(_ position: Double, of duration: Double?, for path: String) {
        let old = read()
        var points = old
        points.note(position, of: duration, for: key(path))
        guard points != old else { return }
        // It's only for convenience: not worth a word if it can't be kept.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(points.text.utf8).write(to: file, options: .atomic)
    }

    private static func read() -> ResumePoints {
        guard let data = try? Data(contentsOf: file) else { return ResumePoints() }
        return ResumePoints(String(decoding: data, as: UTF8.self))
    }

    /// The whole path of a file that may be named from where the program
    /// was started.
    private static func key(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private static let file: URL = {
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
        return data.appendingPathComponent("videos", isDirectory: true).appendingPathComponent("positions")
    }()
}

#endif
