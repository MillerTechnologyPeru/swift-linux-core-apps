//
//  Applications.swift
//  CoreApps
//

import Foundation

/// An installed app, from its freedesktop desktop entry: what the
/// Applications place lists, as the Cacao shell's app grid lists them.
///
/// The `[Desktop Entry]` group is read, with its localized keys in the
/// language of the session.
public struct Application: Hashable, Sendable, Identifiable {

    /// Where an app was installed from, by the folder its entry is in.
    public enum Source: String, Hashable, Sendable {
        /// The system's, in `/usr/share` or `/usr/local/share`.
        case system
        /// The user's own entry, in `~/.local/share/applications`.
        case user
        /// A Flatpak app's, from its exports.
        case flatpak
        /// An AppRuntime bundle's, from `/var/lib/linux-app/.exports`.
        case appRuntime
    }

    /// The desktop file ID: the file's path below `applications/` with `/`
    /// replaced by `-` and without `.desktop`.
    public let id: String

    /// The name, in the session's language when the entry has it there.
    public var name: String

    /// The name as written in `Name`, without a language: searched beside
    /// the translation.
    public var untranslatedName: String

    public var genericName: String?

    public var comment: String?

    /// An icon name to look up in the icon theme, or an absolute path.
    public var icon: String?

    /// The command line, with field codes such as `%f` still in it.
    public var exec: String?

    /// A program that has to be installed for the app to be shown.
    public var tryExec: String?

    /// Whether it runs in a terminal.
    public var terminal: Bool

    /// Words it's found by, in the session's language when it has them.
    public var keywords: [String]

    /// The desktops it's only shown in, when not empty.
    public var onlyShowIn: [String]

    /// The desktops it isn't shown in.
    public var notShowIn: [String]

    /// Whether it's left out of lists of apps.
    public var noDisplay: Bool

    /// Whether the entry is deleted, as when a user overrides a system one.
    public var hidden: Bool

    /// The entry's file.
    public var file: URL

    public var source: Source

    public init(
        id: String,
        name: String,
        untranslatedName: String? = nil,
        genericName: String? = nil,
        comment: String? = nil,
        icon: String? = nil,
        exec: String? = nil,
        tryExec: String? = nil,
        terminal: Bool = false,
        keywords: [String] = [],
        onlyShowIn: [String] = [],
        notShowIn: [String] = [],
        noDisplay: Bool = false,
        hidden: Bool = false,
        file: URL,
        source: Source = .system
    ) {
        self.id = id
        self.name = name
        self.untranslatedName = untranslatedName ?? name
        self.genericName = genericName
        self.comment = comment
        self.icon = icon
        self.exec = exec
        self.tryExec = tryExec
        self.terminal = terminal
        self.keywords = keywords
        self.onlyShowIn = onlyShowIn
        self.notShowIn = notShowIn
        self.noDisplay = noDisplay
        self.hidden = hidden
        self.file = file
        self.source = source
    }
}

// MARK: - Reading

extension Application {

    /// Reads a desktop entry. Nil when it isn't an application or has no
    /// name.
    ///
    /// - Parameter languages: The languages to read localized keys in, most
    ///   wanted first; by default the session's.
    public init?(
        id: String,
        contents: String,
        file: URL,
        source: Source = .system,
        languages: [String] = Applications.sessionLanguages
    ) {
        var values = [String: String]()
        var isMainGroup = false
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }
            if line.hasPrefix("[") {
                isMainGroup = line == "[Desktop Entry]"
                continue
            }
            guard isMainGroup, let separator = line.firstIndex(of: "=") else {
                continue
            }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            // The first of a key wins, as the specification has it.
            if values[key] == nil {
                values[key] = value
            }
        }
        guard values["Type"] == "Application", let untranslatedName = values["Name"].map(Applications.unescape) else {
            return nil
        }
        func localized(_ key: String) -> String? {
            for language in languages {
                if let value = values["\(key)[\(language)]"] { return Applications.unescape(value) }
            }
            return values[key].map(Applications.unescape)
        }
        func list(_ key: String, localized isLocalized: Bool = false) -> [String] {
            let raw = isLocalized
                ? languages.lazy.compactMap { values["\(key)[\($0)]"] }.first ?? values[key]
                : values[key]
            return raw.map(Applications.splitList) ?? []
        }
        self.init(
            id: id,
            name: localized("Name") ?? untranslatedName,
            untranslatedName: untranslatedName,
            genericName: localized("GenericName"),
            comment: localized("Comment"),
            icon: values["Icon"].map(Applications.unescape),
            exec: values["Exec"].map(Applications.unescape),
            tryExec: values["TryExec"].map(Applications.unescape),
            terminal: values["Terminal"] == "true",
            keywords: list("Keywords", localized: true),
            onlyShowIn: list("OnlyShowIn"),
            notShowIn: list("NotShowIn"),
            noDisplay: values["NoDisplay"] == "true",
            hidden: values["Hidden"] == "true",
            file: file,
            source: source
        )
    }

    /// The command to run, split into arguments with field codes removed.
    public var commandLine: [String]? {
        guard let exec else {
            return nil
        }
        let arguments = Applications.splitArguments(exec).filter { argument in
            // %f %F %u %U %i %c %k and deprecated codes stand alone.
            !(argument.count == 2 && argument.hasPrefix("%"))
        }
        return arguments.isEmpty ? nil : arguments.map { $0.replacingOccurrences(of: "%%", with: "%") }
    }

    /// Whether lists of apps show it on these desktops: not `NoDisplay` or
    /// `Hidden`, in `OnlyShowIn` when that names any, not in `NotShowIn`,
    /// and with its `TryExec` program installed.
    public func isShown(
        desktops: [String] = Applications.currentDesktops(),
        isInstalled: (String) -> Bool = { Applications.isInstalled($0) }
    ) -> Bool {
        if noDisplay || hidden { return false }
        let desktops = Set(desktops.map { $0.lowercased() })
        if !onlyShowIn.isEmpty, desktops.isDisjoint(with: onlyShowIn.map { $0.lowercased() }) { return false }
        if !desktops.isDisjoint(with: notShowIn.map { $0.lowercased() }) { return false }
        if let tryExec, !tryExec.isEmpty, !isInstalled(tryExec) { return false }
        return true
    }

    /// Whether a search finds it: each word of it is in the name, the
    /// untranslated name, the generic name, a keyword or the comment,
    /// ignoring case and accents. An empty search finds everything.
    public func matches(search: String) -> Bool {
        let words = search.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let fields = [name, untranslatedName, genericName ?? "", comment ?? ""] + keywords
        return words.allSatisfy { word in
            fields.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    /// Whether its entry is the user's own, which can be moved to the
    /// trash: the system's and Flatpak's are removed by what installed them.
    public var isRemovable: Bool {
        source == .user
    }
}

// MARK: - Finding

/// The installed apps, from the `applications` folders of the session's
/// data folders, and starting them.
public enum Applications {

    /// The data folders, most important first: `$XDG_DATA_HOME`, then each
    /// of `$XDG_DATA_DIRS`.
    public static func dataFolders(environment: [String: String] = ProcessInfo.processInfo.environment) -> [URL] {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let dataHome = environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.local/share"
        let dataDirectories = environment["XDG_DATA_DIRS"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/local/share:/usr/share"
        return ([dataHome] + dataDirectories.split(separator: ":").map(String.init))
            .map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
    }

    /// The `applications` folders, most important first.
    public static func folders(environment: [String: String] = ProcessInfo.processInfo.environment) -> [URL] {
        dataFolders(environment: environment).map { $0.appendingPathComponent("applications", isDirectory: true) }
    }

    /// Where the apps in an `applications` folder were installed from. The
    /// first data folder is the user's.
    public static func source(of folder: URL, userFolder: URL?) -> Application.Source {
        let path = folder.standardizedFileURL.path
        if path.contains("/flatpak/exports/") {
            return .flatpak
        }
        if path.contains("/linux-app/.exports/") {
            return .appRuntime
        }
        if let userFolder, path == userFolder.standardizedFileURL.path {
            return .user
        }
        return .system
    }

    /// Every app in the folders, by name. Where two have the same ID, the
    /// one in the earlier folder wins; hidden ones are left out, and so is
    /// the system's entry a hidden one of the user's stands for.
    public static func installed(in folders: [URL] = Applications.folders(), languages: [String] = sessionLanguages) -> [Application] {
        var apps = [String: Application]()
        let fileManager = FileManager.default
        for folder in folders {
            let source = source(of: folder, userFolder: folders.first)
            // Paths relative to the folder, which make the ID.
            guard let enumerator = fileManager.enumerator(atPath: folder.path) else {
                continue
            }
            for case let relative as String in enumerator where relative.hasSuffix(".desktop") {
                let id = String(relative.dropLast(".desktop".count)).replacingOccurrences(of: "/", with: "-")
                let file = folder.appendingPathComponent(relative)
                guard apps[id] == nil,
                      let contents = try? String(contentsOf: file, encoding: .utf8),
                      let app = Application(id: id, contents: contents, file: file, source: source, languages: languages)
                else {
                    continue
                }
                apps[id] = app
            }
        }
        return apps.values
            .filter { !$0.hidden }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The desktops of the session, from `XDG_CURRENT_DESKTOP`: Cacao's
    /// session sets `Cacao`, which is assumed without it.
    public static func currentDesktops(environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        let desktops = (environment["XDG_CURRENT_DESKTOP"] ?? "").split(separator: ":").map(String.init)
        return desktops.isEmpty ? ["Cacao"] : desktops
    }

    /// Whether a program is installed: an absolute path that can be run, or
    /// a name found in `PATH`.
    public static func isInstalled(_ program: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        if program.hasPrefix("/") {
            return FileManager.default.isExecutableFile(atPath: program)
        }
        return FileOpener.find(program, environment: environment) != nil
    }

    // MARK: Launching

    /// How each terminal takes a command to run, in `FileOpener`'s order.
    static let terminalOptions: [String: [String]] = [
        "x-terminal-emulator": ["-e"],
        "kgx": ["-e"],
        "gnome-terminal": ["--"],
        "ptyxis": ["--"],
        "konsole": ["-e"],
        "foot": [],
        "alacritty": ["-e"],
        "xterm": ["-e"],
    ]

    /// The command that starts an app: its own, or for one that runs in a
    /// terminal, the first terminal installed running it. Nil when there's
    /// no command, or no terminal for one that needs it.
    public static func commandLine(for app: Application, isInstalled: (String) -> Bool = { Applications.isInstalled($0) }) -> [String]? {
        guard let command = app.commandLine else {
            return nil
        }
        guard app.terminal else {
            return command
        }
        guard let terminal = FileOpener.terminals.first(where: isInstalled) else {
            return nil
        }
        return [terminal] + (terminalOptions[terminal] ?? ["-e"]) + command
    }

    /// Starts an app.
    public static func launch(_ app: Application) throws {
        #if os(Linux)
        guard let command = commandLine(for: app) else {
            throw FileOperations.Failure.unsupported(
                app.terminal && app.commandLine != nil
                    ? "“\(app.name)” runs in a terminal, and no terminal was found."
                    : "“\(app.name)” has no command to start it."
            )
        }
        try FileOpener.run(URL(fileURLWithPath: "/usr/bin/env"), command)
        #else
        throw FileOperations.Failure.unsupported("“\(app.name)” runs on Linux.")
        #endif
    }

    // MARK: Icons

    /// The desktop's icon theme, as the Cacao settings service keeps it in
    /// `$XDG_CONFIG_HOME/cacao/settings.json`; the desktop's own,
    /// elementary, when it has none.
    public static func iconThemeName(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let configHome = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? home + "/.config"
        let file = URL(fileURLWithPath: configHome + "/cacao/settings.json")
        guard let data = try? Data(contentsOf: file),
              let settings = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = settings["iconTheme"] as? String, !name.isEmpty
        else {
            return defaultIconThemeName
        }
        return name
    }

    /// The Cacao desktop's icon theme when the settings name none.
    public static let defaultIconThemeName = "elementary"

    /// The icon themes looked in, after the one named: the fallback every
    /// app installs into.
    static let fallbackThemes = ["hicolor"]

    /// The sizes looked for, nearest a size first.
    static func sizes(near size: Int) -> [Int] {
        [16, 22, 24, 32, 48, 64, 96, 128, 256, 512].sorted { abs($0 - size) < abs($1 - size) || (abs($0 - size) == abs($1 - size) && $0 > $1) }
    }

    /// An app's icon file, near a size in pixels: an absolute path, or the
    /// name looked up in an icon theme's `apps`, then `hicolor`, then
    /// `pixmaps`. In each theme a PNG of the nearest size comes first, then
    /// a scalable SVG.
    public static func iconFile(
        named name: String?,
        size: Int,
        theme: String = "Adwaita",
        dataFolders: [URL] = Applications.dataFolders(),
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> URL? {
        guard let name, !name.isEmpty else {
            return nil
        }
        if name.hasPrefix("/") {
            return (name.hasSuffix(".png") || name.hasSuffix(".svg")) && fileExists(name) ? URL(fileURLWithPath: name) : nil
        }
        let sizes = sizes(near: size)
        for theme in [theme] + fallbackThemes {
            var paths = sizes.map { "/icons/\(theme)/\($0)x\($0)/apps/\(name).png" }
            paths.append("/icons/\(theme)/scalable/apps/\(name).svg")
            for path in paths {
                for folder in dataFolders where fileExists(folder.path + path) {
                    return URL(fileURLWithPath: folder.path + path)
                }
            }
        }
        for format in ["png", "svg"] {
            for folder in dataFolders where fileExists(folder.path + "/pixmaps/\(name).\(format)") {
                return URL(fileURLWithPath: folder.path + "/pixmaps/\(name).\(format)")
            }
        }
        return nil
    }

    /// An app's icon as a PNG's contents, near a size in pixels: an SVG is
    /// drawn to one, where gdk-pixbuf is installed.
    public static func iconData(named name: String?, size: Int) -> Data? {
        guard let file = iconFile(named: name, size: size) else {
            return nil
        }
        if file.pathExtension == "svg" {
            return RenderedIcons.png(ofSVG: file.path, pixels: size)
        }
        return try? Data(contentsOf: file)
    }

    // MARK: Values

    /// The languages of the session, most wanted first, for localized keys:
    /// from `LC_ALL`, `LC_MESSAGES` or `LANG`, as the specification matches
    /// them. `es_PE.UTF-8@euro` gives `es_PE@euro`, `es_PE`, `es@euro`, `es`.
    public static var sessionLanguages: [String] {
        languages(environment: ProcessInfo.processInfo.environment)
    }

    public static func languages(environment: [String: String]) -> [String] {
        let locale = ["LC_ALL", "LC_MESSAGES", "LANG"].lazy
            .compactMap { environment[$0] }
            .first { !$0.isEmpty } ?? ""
        guard locale != "C", locale != "POSIX", !locale.hasPrefix("C.") else { return [] }
        var rest = Substring(locale)
        var modifier: Substring?
        if let at = rest.firstIndex(of: "@") {
            modifier = rest[rest.index(after: at)...]
            rest = rest[..<at]
        }
        if let dot = rest.firstIndex(of: ".") {
            rest = rest[..<dot]
        }
        let parts = rest.split(separator: "_", maxSplits: 1)
        guard let language = parts.first.map(String.init), !language.isEmpty else { return [] }
        let country = parts.count > 1 ? String(parts[1]) : nil
        var languages = [String]()
        if let country, let modifier { languages.append("\(language)_\(country)@\(modifier)") }
        if let country { languages.append("\(language)_\(country)") }
        if let modifier { languages.append("\(language)@\(modifier)") }
        languages.append(language)
        return languages
    }

    /// A list value, `a;b;c;`, split on the semicolons that aren't escaped.
    static func splitList(_ value: String) -> [String] {
        var items = [String]()
        var current = ""
        var escaped = false
        for character in value {
            if escaped {
                current.append(character == ";" ? ";" : "\\")
                if character != ";" { current.append(character) }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == ";" {
                items.append(unescape(current))
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { items.append(unescape(current)) }
        return items.filter { !$0.isEmpty }
    }

    static func unescape(_ value: String) -> String {
        var result = ""
        var iterator = value.makeIterator()
        while let character = iterator.next() {
            guard character == "\\", let next = iterator.next() else {
                result.append(character)
                continue
            }
            switch next {
            case "s": result.append(" ")
            case "n": result.append("\n")
            case "t": result.append("\t")
            case "r": result.append("\r")
            case "\\": result.append("\\")
            default:
                result.append(character)
                result.append(next)
            }
        }
        return result
    }

    /// Splits an Exec value on spaces, honoring double quotes.
    static func splitArguments(_ exec: String) -> [String] {
        var arguments = [String]()
        var current = ""
        var quoted = false
        var escaped = false
        var hasArgument = false
        for character in exec {
            if escaped {
                current.append(character)
                escaped = false
            } else if quoted && character == "\\" {
                escaped = true
            } else if character == "\"" {
                quoted.toggle()
                hasArgument = true
            } else if character == " " && !quoted {
                if hasArgument || !current.isEmpty {
                    arguments.append(current)
                }
                current = ""
                hasArgument = false
            } else {
                current.append(character)
            }
        }
        if hasArgument || !current.isEmpty {
            arguments.append(current)
        }
        return arguments
    }
}
