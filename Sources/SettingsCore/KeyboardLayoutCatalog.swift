//
//  KeyboardLayoutCatalog.swift
//  CoreApps
//

import Foundation

/// The keyboard layouts there are, with their names, from XKB's list of
/// them, `evdev.lst`.
public struct KeyboardLayoutCatalog: Hashable, Sendable {

    public struct Layout: Hashable, Sendable, Identifiable {

        /// Its name in the settings: `de`, or `de+nodeadkeys`.
        public let id: String

        /// What it's called, such as "German (no dead keys)".
        public let title: String

        public var source: InputSource { InputSource(name: id) }
    }

    /// Every layout, by title.
    public let layouts: [Layout]

    private let titles: [String: String]

    public init(layouts: [Layout] = []) {
        self.layouts = layouts.sorted { ($0.title, $0.id) < ($1.title, $1.id) }
        titles = Dictionary(layouts.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    }

    /// Reads the list: sections that start with `!` and their name, and a
    /// line for each of their things. A layout's line is its name and
    /// title, and a variant's its name, its layout's and a colon, and its
    /// title.
    public init(list: String) {
        var layouts: [Layout] = []
        var section = ""
        for line in list.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("!") {
                section = line.dropFirst().trimmingCharacters(in: .whitespaces)
                continue
            }
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let name = String(parts[0])
            let rest = parts[1].trimmingCharacters(in: .whitespaces)
            switch section {
            // The one the user would write themself.
            case "layout" where name != "custom":
                layouts.append(Layout(id: name, title: rest))
            case "variant":
                guard let colon = rest.firstIndex(of: ":") else { continue }
                let title = rest[rest.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                layouts.append(Layout(id: rest[..<colon] + "+" + name, title: title))
            default:
                continue
            }
        }
        self.init(layouts: layouts)
    }

    /// The system's list, or an empty one where there's no XKB.
    public static func installed(environment: [String: String] = ProcessInfo.processInfo.environment) -> KeyboardLayoutCatalog {
        let root = environment["XKB_CONFIG_ROOT"].flatMap { $0.isEmpty ? nil : $0 } ?? "/usr/share/X11/xkb"
        for name in ["evdev.lst", "base.lst"] {
            if let list = try? String(contentsOfFile: "\(root)/rules/\(name)", encoding: .utf8) {
                return KeyboardLayoutCatalog(list: list)
            }
        }
        return KeyboardLayoutCatalog()
    }

    /// What a source is called, or its name when it isn't in the list.
    public func title(of source: InputSource) -> String {
        titles[source.name] ?? source.name
    }

    /// The layouts with every word typed somewhere in their title or name.
    public func matching(_ query: String) -> [Layout] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return layouts }
        return layouts.filter { layout in
            let text = layout.title.lowercased() + " " + layout.id
            return words.allSatisfy { text.contains($0) }
        }
    }

    /// The most layouts a keyboard can have at once: XKB's limit.
    public static let limit = 4

    /// The layouts typed in when none are chosen: the session's, from the
    /// environment the window server has too, or else XKB's own.
    public static func sessionSources(environment: [String: String] = ProcessInfo.processInfo.environment) -> [InputSource] {
        func list(_ name: String) -> [String] {
            (environment[name] ?? "").split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        }
        let layouts = list("XKB_DEFAULT_LAYOUT")
        let variants = list("XKB_DEFAULT_VARIANT")
        let sources = layouts.enumerated().compactMap { index, layout -> InputSource? in
            guard !layout.isEmpty else { return nil }
            let variant = index < variants.count ? variants[index] : ""
            return InputSource(name: variant.isEmpty ? layout : layout + "+" + variant)
        }
        return sources.isEmpty ? [InputSource(name: "us")] : sources
    }
}

/// A key to do something with while typing: an XKB option of a group.
public struct KeyChoice: Hashable, Sendable, Identifiable {

    /// The option without its group, or an empty string for the layout's
    /// own key, with no option.
    public let id: String

    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    /// Keys that start a composed character, such as é from the key, a
    /// quote and e: the `compose` group. The Super keys are the desktop's
    /// Command, so they aren't offered.
    public static let compose = [
        KeyChoice(id: "", title: "Off"),
        KeyChoice(id: "ralt", title: "Right Alt"),
        KeyChoice(id: "rctrl", title: "Right Control"),
        KeyChoice(id: "menu", title: "Menu"),
        KeyChoice(id: "caps", title: "Caps Lock"),
        KeyChoice(id: "ins", title: "Insert"),
        KeyChoice(id: "prsc", title: "Print Screen"),
        KeyChoice(id: "sclk", title: "Scroll Lock"),
    ]

    /// Keys held for a key's other characters: the `lv3` group.
    public static let alternateCharacters = [
        KeyChoice(id: "", title: "The Layout's"),
        KeyChoice(id: "ralt_switch", title: "Right Alt"),
        KeyChoice(id: "lalt_switch", title: "Left Alt"),
        KeyChoice(id: "switch", title: "Right Control"),
        KeyChoice(id: "menu_switch", title: "Menu"),
        KeyChoice(id: "ralt_alt", title: "None"),
    ]
}
