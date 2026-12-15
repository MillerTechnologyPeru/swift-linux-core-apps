//
//  RemovableMedia.swift
//  CoreApps
//

import Foundation

/// What's on a disk or a card put in, by the folders that say so. The
/// names are the freedesktop.org specification's for content types, which
/// apps for them have among the types they open.
public enum MediaKind: String, CaseIterable, Hashable, Sendable, Identifiable {

    case photos = "x-content/image-dcf"

    case player = "x-content/audio-player"

    case dvd = "x-content/video-dvd"

    public var id: String { rawValue }

    /// Its type, as `mimeapps.list` and the desktop's settings name it.
    public var type: String { rawValue }

    public var title: String {
        switch self {
        case .photos: "Photos"
        case .player: "Music Player"
        case .dvd: "DVD Video"
        }
    }

    /// What's on a volume mounted at a folder, or nil for files like any.
    public init?(in folder: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        func has(_ name: String, isFolder: Bool) -> Bool {
            names.contains { found in
                guard found.lowercased() == name else { return false }
                var isDirectory: ObjCBool = false
                let path = folder.appendingPathComponent(found).path
                return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue == isFolder
            }
        }
        if has("video_ts", isFolder: true) {
            self = .dvd
        } else if has("dcim", isFolder: true) {
            self = .photos
        } else if has(".is_audio_player", isFolder: false) {
            self = .player
        } else {
            return nil
        }
    }
}
