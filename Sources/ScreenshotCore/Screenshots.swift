//
//  Screenshots.swift
//  CoreApps
//

// What the Screenshot app asks for and shows. The desktop takes the
// pictures: the shell's CacaoScreenshot chooses a screen, window or area,
// saves the picture in Screenshots in the user's Pictures, or copies it,
// and says so. The app sets it going and lists what it saved.

import FilesCore
import Foundation

/// What a screenshot is of.
public enum ScreenshotMode: String, CaseIterable, Hashable, Identifiable, Sendable {

    case screen
    case window
    case area

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .screen: "Screen"
        case .window: "Window"
        case .area: "Area"
        }
    }
}

/// A screenshot to take.
public struct ScreenshotRequest: Hashable, Sendable {

    public var mode: ScreenshotMode

    /// Seconds to wait before taking it.
    public var delay: Int

    /// Whether the pointer is in the picture.
    public var showsPointer: Bool

    /// Whether the picture is copied rather than saved.
    public var copiesToClipboard: Bool

    public init(mode: ScreenshotMode = .screen, delay: Int = 0, showsPointer: Bool = false, copiesToClipboard: Bool = false) {
        self.mode = mode
        self.delay = delay
        self.showsPointer = showsPointer
        self.copiesToClipboard = copiesToClipboard
    }

    /// The delays offered, in seconds.
    public static let delays = [0, 3, 5, 10]

    /// CacaoScreenshot's arguments for it. A window or an area is chosen
    /// in its overlay, which starts in that mode.
    public var arguments: [String] {
        var arguments = ["--\(mode.rawValue)"]
        if delay > 0 { arguments += ["--delay", String(delay)] }
        if showsPointer { arguments.append("--pointer") }
        if copiesToClipboard { arguments.append("--clipboard") }
        return arguments
    }

    /// The request as an app makes it before it closes: a screen is taken
    /// a second later at the soonest, once the app's window has gone.
    public var takenAfterClosing: ScreenshotRequest {
        var request = self
        if mode == .screen { request.delay = max(delay, 1) }
        return request
    }
}

/// The shell's screenshot tool.
public enum ScreenshotTool {

    /// Its program's name.
    public static let program = "CacaoScreenshot"

    /// Where it is, if it's installed.
    public static func locate(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        FileOpener.find(program, environment: environment)
            ?? [URL(fileURLWithPath: "/usr/bin/\(program)")].first {
                FileManager.default.isExecutableFile(atPath: $0.path)
            }
    }
}

/// A screenshot that was saved.
public struct SavedScreenshot: Hashable, Identifiable, Sendable {

    public var url: URL

    public var date: Date

    public var id: URL { url }

    public var name: String { url.deletingPathExtension().lastPathComponent }

    public init(url: URL, date: Date) {
        self.url = url
        self.date = date
    }
}

/// Where screenshots are saved, and the ones there.
public enum SavedScreenshots {

    /// Screenshots in the user's Pictures, where CacaoScreenshot saves.
    public static func folder(_ folders: UserFolders = UserFolders()) -> URL {
        folders.url(for: .pictures).appendingPathComponent("Screenshots", isDirectory: true)
    }

    /// The pictures there, newest first.
    public static func list(in folder: URL, limit: Int = 100) -> [SavedScreenshot] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        )) ?? []
        return files
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .compactMap { url -> SavedScreenshot? in
                let values = try? url.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile != false else { return nil }
                return SavedScreenshot(url: url, date: values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.date != $1.date ? $0.date > $1.date : $0.name > $1.name }
            .prefix(limit)
            .map { $0 }
    }
}
