//
//  UnreadableFile.swift
//  CoreApps
//

// A guest's data is its host's to keep.
#if Native || Apple

import Foundation

/// Moves a file an app couldn't read out of the way, so that the app's next
/// save doesn't write over what may still be recovered: "calendar.json"
/// becomes "calendar (unreadable).json".
///
/// - Returns: Where the file is now, or `nil` if it couldn't be moved and
///   mustn't be written to.
public func setAsideUnreadable(_ file: URL) -> URL? {
    let folder = file.deletingLastPathComponent()
    let stem = file.deletingPathExtension().lastPathComponent, suffix = file.pathExtension
    var number = 1
    while true {
        let name = stem + (number == 1 ? " (unreadable)" : " (unreadable \(number))") + (suffix.isEmpty ? "" : "." + suffix)
        let destination = folder.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: destination.path) {
            return (try? FileManager.default.moveItem(at: file, to: destination)) == nil ? nil : destination
        }
        number += 1
    }
}

#endif
