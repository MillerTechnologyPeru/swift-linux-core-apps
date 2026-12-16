//
//  PlaybackMemory.swift
//  CoreApps
//

// A guest's files are lent to it by its host, and have no lasting path.
#if Native || Apple

import CoreAppsUI
import Foundation
import VideosCore

/// Where videos were left, kept between runs.
enum PlaybackMemory {

    static func position(for path: String) -> Double? {
        read().position(for: key(path))
    }

    static func note(_ position: Double, of duration: Double?, for path: String) {
        let old = read()
        var points = old
        points.note(position, of: duration, for: key(path))
        guard points != old else { return }
        KeptFile.write(Data(points.text.utf8), to: "positions", of: "videos")
    }

    private static func read() -> ResumePoints {
        guard let data = KeptFile.read("positions", of: "videos") else { return ResumePoints() }
        return ResumePoints(String(decoding: data, as: UTF8.self))
    }

    /// The whole path of a file that may be named from where the program
    /// was started.
    private static func key(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }
}

#endif
