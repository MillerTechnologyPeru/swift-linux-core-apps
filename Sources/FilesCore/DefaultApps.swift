//
//  DefaultApps.swift
//  CoreApps
//

import Foundation

/// Which app opens what: the apps installed, with the choices
/// `mimeapps.list` keeps, as the freedesktop.org specification for MIME
/// applications has them. Other programs and the desktop portal read the
/// same file.
///
/// A link's type is `x-scheme-handler/` and its scheme.
public struct DefaultApps: Sendable {

    /// The apps installed, hidden ones left out.
    public let apps: [Application]

    private let byID: [String: Application]

    private let lists: [AssociationList]

    private let types: FileTypes

    /// - Parameters:
    ///   - apps: The apps installed, `NoDisplay` ones too: one may be a
    ///     handler without being in lists of apps.
    ///   - lists: The files of choices, the most important first.
    public init(apps: [Application], lists: [AssociationList], types: FileTypes = .installed) {
        self.apps = apps.filter { !$0.hidden }
        byID = Dictionary(self.apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.lists = lists
        self.types = types
    }

    /// As the session has it now.
    public static func current(environment: [String: String] = ProcessInfo.processInfo.environment) -> DefaultApps {
        DefaultApps(
            apps: Applications.installed(in: Applications.folders(environment: environment)),
            lists: files(environment: environment).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.map(AssociationList.init)
        )
    }

    // MARK: Looking up

    /// The app with an ID, such as `org.pureswift.files`.
    public func app(id: String) -> Application? {
        byID[id]
    }

    /// The app that opens a type: the one chosen, or the first that can,
    /// for the type or for one it's a kind of.
    public func app(for type: String) -> Application? {
        for type in [type] + types.ancestors(of: type) {
            for list in lists {
                if let app = list.defaults[type]?.lazy.compactMap({ byID[$0] }).first { return app }
            }
            if let app = apps(declaring: type).first { return app }
        }
        return nil
    }

    /// Every app that can open a type, the one that does first.
    public func apps(for type: String) -> [Application] {
        var found: [Application] = []
        if let app = app(for: type) { found.append(app) }
        for type in [type] + types.ancestors(of: type) {
            for app in apps(declaring: type) where !found.contains(where: { $0.id == app.id }) {
                found.append(app)
            }
        }
        return found
    }

    /// The apps for a type itself, the one that opens it first: not those
    /// that open it only as a kind of another, as a text editor does a
    /// calendar.
    public func apps(forExactly type: String) -> [Application] {
        let apps = apps(declaring: type)
        guard let first = app(for: type), let index = apps.firstIndex(where: { $0.id == first.id }) else { return apps }
        return [first] + apps[..<index] + apps[(index + 1)...]
    }

    /// The apps with a type itself: those the files add, then those whose
    /// entries have it, without those the files take away.
    private func apps(declaring type: String) -> [Application] {
        var found: [Application] = []
        var removed = Set<String>()
        for list in lists {
            for id in list.added[type] ?? [] where !removed.contains(id) {
                if let app = byID[id], !found.contains(where: { $0.id == id }) { found.append(app) }
            }
            removed.formUnion(list.removed[type] ?? [])
        }
        for app in apps where app.mimeTypes.contains(type) && !removed.contains(app.id) {
            if !found.contains(where: { $0.id == app.id }) { found.append(app) }
        }
        return found
    }

    /// The app for a file, a folder or a link.
    public func app(opening url: URL) -> Application? {
        app(for: type(of: url))
    }

    private func type(of url: URL) -> String {
        if url.isFileURL { return types.type(of: url) }
        return "x-scheme-handler/" + (url.scheme?.lowercased() ?? "")
    }

    // MARK: The files

    /// The files choices are in, the most important first: the user's, the
    /// system's, then those beside the apps' entries, each the desktop's
    /// own before every desktop's.
    public static func files(environment: [String: String] = ProcessInfo.processInfo.environment) -> [URL] {
        let names = Applications.currentDesktops(environment: environment).map { $0.lowercased() + "-mimeapps.list" } + ["mimeapps.list"]
        let system = (environment["XDG_CONFIG_DIRS"].flatMap { $0.isEmpty ? nil : $0 } ?? "/etc/xdg")
            .split(separator: ":").map { URL(fileURLWithPath: String($0), isDirectory: true) }
        let folders = [configFolder(environment: environment)] + system + Applications.folders(environment: environment)
        return folders.flatMap { folder in names.map { folder.appendingPathComponent($0) } }
    }

    static func configFolder(environment: [String: String]) -> URL {
        if let folder = environment["XDG_CONFIG_HOME"], folder.hasPrefix("/") {
            return URL(fileURLWithPath: folder, isDirectory: true)
        }
        let home = environment["HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".config", isDirectory: true)
    }

    /// Has an app open some types from now on, for the user; nil for
    /// whichever would without a choice.
    public static func choose(_ app: Application?, for types: [String], environment: [String: String] = ProcessInfo.processInfo.environment) throws {
        let folder = configFolder(environment: environment)
        // The desktop's own file would win over the one every desktop
        // reads, so a choice in it is changed there.
        let own = files(environment: environment).filter { $0.deletingLastPathComponent().path == folder.path }
        for file in own {
            let isCommon = file.lastPathComponent == "mimeapps.list"
            guard let text = (try? String(contentsOf: file, encoding: .utf8)) ?? (isCommon ? "" : nil) else { continue }
            let chosen = AssociationList(text).defaults
            let relevant = isCommon ? types : types.filter { chosen[$0] != nil }
            guard !relevant.isEmpty else { continue }
            var changed = text
            for type in relevant {
                changed = AssociationList.setting(changed, group: "Default Applications", key: type, ids: app.map { [$0.id] } ?? [])
                // An app whose entry doesn't have the type is added to
                // those that do, as the specification asks.
                if isCommon, let app, !app.mimeTypes.contains(type) {
                    let added = AssociationList(changed).added[type] ?? []
                    if !added.contains(app.id) {
                        changed = AssociationList.setting(changed, group: "Added Associations", key: type, ids: added + [app.id])
                    }
                }
            }
            guard changed != text else { continue }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try changed.write(to: file, atomically: true, encoding: .utf8)
        }
    }
}

/// A `mimeapps.list`: the app each type opens with, and the apps added to
/// and taken from those that can open it, by desktop file ID.
public struct AssociationList: Equatable, Sendable {

    public private(set) var defaults: [String: [String]] = [:]

    public private(set) var added: [String: [String]] = [:]

    public private(set) var removed: [String: [String]] = [:]

    public init(_ text: String) {
        var group = ""
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                group = line
                continue
            }
            guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let type = line[..<equals].trimmingCharacters(in: .whitespaces)
            let ids = line[line.index(after: equals)...].split(separator: ";").map {
                let name = $0.trimmingCharacters(in: .whitespaces)
                return name.hasSuffix(".desktop") ? String(name.dropLast(8)) : name
            }
            switch group {
            case "[Default Applications]": defaults[type] = ids
            case "[Added Associations]": added[type] = ids
            case "[Removed Associations]": removed[type] = ids
            default: break
            }
        }
    }

    /// The text with a key's apps changed, or the key taken out with none,
    /// and everything else as it was.
    static func setting(_ text: String, group: String, key: String, ids: [String]) -> String {
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        while lines.last?.isEmpty == true { lines.removeLast() }
        let line = ids.isEmpty ? nil : "\(key)=" + ids.map { "\($0).desktop;" }.joined()
        let header = "[\(group)]"
        func trimmed(_ index: Int) -> String { lines[index].trimmingCharacters(in: .whitespaces) }
        if let start = lines.indices.first(where: { trimmed($0) == header }) {
            let end = lines.indices.first { $0 > start && trimmed($0).hasPrefix("[") } ?? lines.endIndex
            let existing = (start + 1 ..< end).first {
                trimmed($0).split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) == key
            }
            if let existing {
                if let line { lines[existing] = line } else { lines.remove(at: existing) }
            } else if let line {
                // After the last that says something, before a blank line.
                let last = (start ..< end).last { !trimmed($0).isEmpty } ?? start
                lines.insert(line, at: last + 1)
            }
        } else if let line {
            if !lines.isEmpty { lines.append("") }
            lines += [header, line]
        }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }
}

/// A kind of thing people choose an app for, as Settings lists them.
public enum DefaultAppKind: String, CaseIterable, Hashable, Sendable, Identifiable {

    case web, mail, calendar, contacts, music, video, photos, documents, text, folders

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .web: "Web"
        case .mail: "Mail"
        case .calendar: "Calendar"
        case .contacts: "Contacts"
        case .music: "Music"
        case .video: "Video"
        case .photos: "Photos"
        case .documents: "Documents"
        case .text: "Text"
        case .folders: "Folders"
        }
    }

    /// The type that says which apps are for it.
    public var mainType: String {
        switch self {
        case .web: "x-scheme-handler/http"
        case .mail: "x-scheme-handler/mailto"
        case .calendar: "text/calendar"
        case .contacts: "text/vcard"
        case .music: "audio/mpeg"
        case .video: "video/mp4"
        case .photos: "image/jpeg"
        case .documents: "application/pdf"
        case .text: "text/plain"
        case .folders: FileTypes.folder
        }
    }

    /// What else goes with it, ending in `/*` for every type of one sort
    /// that the app has.
    private var others: [String] {
        switch self {
        case .web: ["x-scheme-handler/https", "text/html", "application/xhtml+xml"]
        case .music: ["audio/*"]
        case .video: ["video/*"]
        case .photos: ["image/*"]
        case .mail, .calendar, .contacts, .documents, .text, .folders: []
        }
    }

    /// The types to have an app open when it's chosen for this.
    public func types(for app: Application) -> [String] {
        var types = [mainType]
        for other in others {
            let matching = other.hasSuffix("/*")
                ? app.mimeTypes.filter { $0.hasPrefix(other.dropLast()) }
                : [other]
            types += matching.filter { !types.contains($0) }
        }
        return types
    }
}
