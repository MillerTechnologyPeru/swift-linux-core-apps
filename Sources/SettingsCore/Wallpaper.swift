//
//  Wallpaper.swift
//  CoreApps
//

import FilesCore
import Foundation

public extension DesktopValues {

    static let backgroundNamespace = "org.gnome.desktop.background"
}

public extension DesktopKey<String> {

    /// The picture behind the desktop, as a `file` URI, and the one when
    /// it's dark; empty for the desktop's own.
    static let wallpaper = DesktopKey(DesktopValues.backgroundNamespace, "picture-uri")

    static let darkWallpaper = DesktopKey(DesktopValues.backgroundNamespace, "picture-uri-dark")

    /// The color around a picture that doesn't fill the screen, as `#rrggbb`.
    static let wallpaperColor = DesktopKey(DesktopValues.backgroundNamespace, "primary-color")
}

public extension DesktopKey<WallpaperPlacement> {

    static let wallpaperPlacement = DesktopKey(DesktopValues.backgroundNamespace, "picture-options")
}

/// How a picture fills the screen, by GNOME's names.
public enum WallpaperPlacement: String, CaseIterable, SettingRepresentable, Identifiable {

    /// All of the screen, cutting off what doesn't fit.
    case fill = "zoom"
    /// As large as it goes whole.
    case fit = "scaled"
    case stretch = "stretched"
    case center = "centered"
    case none

    public var id: String { rawValue }

    /// Those to choose from.
    public static let choices: [WallpaperPlacement] = [.fill, .fit, .stretch, .center]

    public var title: String {
        switch self {
        case .fill: "Fill Screen"
        case .fit: "Fit to Screen"
        case .stretch: "Stretch"
        case .center: "Center"
        case .none: "None"
        }
    }

    /// GNOME's other ways, across screens and tiled, fill the screen here.
    public init?(settingValue: SettingValue) {
        guard case let .string(name) = settingValue else { return nil }
        self = WallpaperPlacement(rawValue: name) ?? .fill
    }
}

/// A wallpaper to choose: a picture, or two of the same thing, one for light
/// and one for dark.
public struct WallpaperChoice: Hashable, Sendable, Identifiable {

    public let light: URL

    /// The one for dark, where that's another.
    public let dark: URL?

    public let title: String

    public init(_ picture: URL) {
        light = picture
        dark = nil
        title = picture.deletingPathExtension().lastPathComponent
    }

    public init(light: URL, dark: URL, name: String) {
        self.light = light
        self.dark = dark
        title = name.split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    public var id: URL { light }

    /// Whether a picture is either of its own.
    public func contains(_ picture: URL?) -> Bool {
        guard let path = picture?.standardizedFileURL.path else { return false }
        return light.standardizedFileURL.path == path || dark?.standardizedFileURL.path == path
    }
}

/// The pictures there are for the desktop.
public enum Wallpapers {

    /// How the names of two that go together end, as GNOME's do and others'.
    private static let pairEndings = [("-l", "-d"), ("-light", "-dark"), ("-day", "-night")]

    /// Where a setting's URI is, or `nil` for the desktop's own.
    public static func file(_ uri: String?) -> URL? {
        guard let uri, !uri.isEmpty else { return nil }
        if uri.hasPrefix("/") {
            return URL(fileURLWithPath: uri)
        }
        guard let url = URL(string: uri), url.isFileURL else { return nil }
        return url
    }

    /// The picture for now: the dark one when the desktop's dark and there
    /// is one.
    public static func file(in values: DesktopValues, isDark: Bool) -> URL? {
        (isDark ? file(values[.darkWallpaper]) : nil) ?? file(values[.wallpaper])
    }

    /// The color a setting names as `#rrggbb`, or `nil` for anything else.
    public static func color(_ text: String?) -> AccentColor? {
        guard let text, text.count == 7, text.hasPrefix("#") else { return nil }
        return UInt32(text.dropFirst(), radix: 16).map(AccentColor.init(hex:))
    }

    /// Where they're looked for: those installed for everyone, the user's,
    /// and the user's pictures.
    public static func folders(
        home: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [URL] {
        let shared = (environment["XDG_DATA_DIRS"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/local/share:/usr/share")
            .split(separator: ":").map { URL(fileURLWithPath: String($0), isDirectory: true) }
        let own = environment["XDG_DATA_HOME"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0, isDirectory: true) : nil }
            ?? home.appendingPathComponent(".local/share", isDirectory: true)
        return (shared + [own]).map { $0.appendingPathComponent("backgrounds", isDirectory: true) }
            + [UserFolders(home: home).url(for: .pictures)]
    }

    /// The pictures in some folders and the folders in those, by name, as
    /// many as are worth showing. One chosen from elsewhere is first.
    public static func list(in folders: [URL], chosen: URL? = nil, limit: Int = 40) -> [URL] {
        var found: [URL] = []
        func look(in folder: URL, depth: Int) {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
            )) ?? []
            for item in items.sorted(by: { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }) {
                if Picture.canBe(item) {
                    found.append(item)
                } else if depth > 0, (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    look(in: item, depth: depth - 1)
                }
            }
        }
        for folder in folders {
            look(in: folder, depth: 1)
        }
        if let chosen {
            let path = chosen.standardizedFileURL.path
            if !found.prefix(limit).contains(where: { $0.standardizedFileURL.path == path }) {
                found.insert(chosen, at: 0)
            }
        }
        return Array(found.prefix(limit))
    }

    /// The wallpapers in some folders, with two pictures that are the light
    /// and the dark of one thing as one. One chosen from elsewhere is first.
    public static func choices(in folders: [URL], chosen: URL? = nil, limit: Int = 80) -> [WallpaperChoice] {
        var found = choices(of: list(in: folders, limit: .max))
        if let chosen, !found.prefix(limit).contains(where: { $0.contains(chosen) }) {
            found.insert(WallpaperChoice(chosen), at: 0)
        }
        return Array(found.prefix(limit))
    }

    /// Pictures as wallpapers: those whose names are the same but for how
    /// they end, in the same folder, are one, where the light one was.
    static func choices(of pictures: [URL]) -> [WallpaperChoice] {
        func key(_ folder: URL, _ name: String) -> String { folder.path + "/" + name.lowercased() }
        let byName = Dictionary(
            pictures.map { (key($0.deletingLastPathComponent(), $0.deletingPathExtension().lastPathComponent), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var pairs: [URL: WallpaperChoice] = [:]
        var dark: Set<URL> = []
        for picture in pictures {
            let name = picture.deletingPathExtension().lastPathComponent
            for (lightEnding, darkEnding) in pairEndings where name.lowercased().hasSuffix(lightEnding) {
                let stem = String(name.dropLast(lightEnding.count))
                guard !stem.isEmpty, let other = byName[key(picture.deletingLastPathComponent(), stem + darkEnding)] else { continue }
                pairs[picture] = WallpaperChoice(light: picture, dark: other, name: stem)
                dark.insert(other)
            }
        }
        return pictures.filter { !dark.contains($0) }.map { pairs[$0] ?? WallpaperChoice($0) }
    }
}
