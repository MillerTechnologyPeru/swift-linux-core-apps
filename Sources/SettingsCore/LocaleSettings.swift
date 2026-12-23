//
//  LocaleSettings.swift
//  CoreApps
//

import Foundation
#if canImport(DBus)
import DBus
#endif

public extension DesktopValues {

    static let regionNamespace = "org.gnome.system.locale"

    /// The desktop's own, which only swift-linux-shell serves.
    static let languageNamespace = "org.pureswift.cacao.locale"
}

public extension DesktopKey<String> {

    /// The user's language, and the region whose formats they use, as the C
    /// library's locales such as `de_DE.UTF-8`; empty for the system's. The
    /// next session starts with them.
    static let language = DesktopKey(DesktopValues.languageNamespace, "language")

    static let region = DesktopKey(DesktopValues.regionNamespace, "region")
}

// MARK: - Locales

/// One of the C library's locales, such as `sr_RS.UTF-8@latin`.
public struct SystemLocale: Hashable, Sendable, Identifiable {

    /// Its name as programs are given it.
    public let id: String

    public init(id: String) {
        self.id = id
    }

    /// Foundation's name for it: `de_DE`.
    public var identifier: String {
        String(id.prefix { $0 != "." && $0 != "@" })
    }

    public var locale: Locale {
        Locale(identifier: identifier)
    }

    /// Its language and country, in that language and then in English.
    public var title: String {
        let own = locale.localizedString(forIdentifier: identifier) ?? identifier
        return own.prefix(1).uppercased() + own.dropFirst()
    }

    public var englishTitle: String {
        Locale(identifier: "en_US").localizedString(forIdentifier: identifier) ?? identifier
    }

    public func matches(_ query: String) -> Bool {
        let text = (title + " " + englishTitle + " " + id).lowercased()
        return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) }
    }

    /// How the region writes the date, the time and an amount.
    public func example(_ date: Date, timeZone: TimeZone = .current) -> (date: String, time: String, number: String) {
        func text(_ template: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let number = NumberFormatter()
        number.locale = locale
        number.numberStyle = .currency
        return (text("EEEEdMMMMy"), text("jmm"), number.string(from: 1234.56) ?? "")
    }
}

/// The locales the C library has here, which are those a program can be
/// in: the system's makers choose which are made.
public enum SystemLocales {

    /// Those in a folder: in its archive, and in folders of their own.
    public static func installed(in folder: String = "/usr/lib/locale") -> [SystemLocale] {
        var names = (try? Data(contentsOf: URL(fileURLWithPath: folder + "/locale-archive"), options: .mappedIfSafe))
            .map(names(inArchive:)) ?? []
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
            if FileManager.default.fileExists(atPath: folder + "/\(name)/LC_TIME") {
                names.append(name)
            }
        }
        return choices(names)
    }

    /// What to offer of some names: a language in a country in UTF-8, once.
    public static func choices(_ names: [String]) -> [SystemLocale] {
        var locales: Set<SystemLocale> = []
        for name in names {
            let parts = name.split(separator: "@", maxSplits: 1)
            guard let first = parts.first else { continue }
            let halves = first.split(separator: ".", maxSplits: 1)
            guard halves.count == 2, halves[0].contains("_"),
                  ["utf8", "utf-8"].contains(halves[1].lowercased())
            else { continue }
            // The C library takes either way of writing it; this one's what
            // everything else expects.
            locales.insert(SystemLocale(id: halves[0] + ".UTF-8" + (parts.count == 2 ? "@" + parts[1] : "")))
        }
        return locales.map { ($0.title, $0) }.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
    }

    /// The names in glibc's archive of locales: a table of hashes, each
    /// with where its name is and where its locale is.
    static func names(inArchive data: Data) -> [String] {
        data.withUnsafeBytes { bytes in
            func word(_ offset: Int) -> UInt32? {
                guard offset >= 0, offset + 4 <= bytes.count else { return nil }
                return bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            }
            // A word as an Int, which on a 32-bit target holds less than a word does:
            // one too big for it cannot be an offset or a count in this file.
            func offsetWord(_ offset: Int) -> Int? { word(offset).flatMap { Int(exactly: $0) } }
            guard word(0) == 0xDE02_0109, let table = offsetWord(8), let size = offsetWord(16), size < 1_000_000 else { return [] }
            var names: [String] = []
            for index in 0..<size {
                let entry = table + index * 12
                guard let name = offsetWord(entry + 4), let locale = offsetWord(entry + 8) else { break }
                guard name > 0, locale > 0, name < bytes.count else { continue }
                let text = bytes[name..<min(name + 64, bytes.count)].prefix { $0 != 0 }
                names.append(String(decoding: text, as: UTF8.self))
            }
            return names
        }
    }
}

// MARK: - The system's locale

/// The system's own locale, which the login screen and other users have,
/// through systemd's locale1 or one that does as it does.
public final class SystemLocaleClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    public static func connect(address: String? = nil) async throws -> SystemLocaleClient {
        SystemLocaleClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    /// The variables it's made of, as `LANG=en_US.UTF-8`, or `nil` when the
    /// service isn't there.
    public func read() async -> [String]? {
        guard case let .array(list)? = try? await connection.getProperty(
            destination: SystemBus.localeName, path: SystemBus.localePath, interface: SystemBus.localeInterface, name: "Locale"
        ) else { return nil }
        return list.compactMap(\.stringValue)
    }

    /// Changes its language, and leaves the rest of it.
    public func setLanguage(_ name: String) async throws {
        let variables = Self.variables(await read() ?? [], language: name)
        try await connection.callAsking(
            destination: SystemBus.localeName, path: SystemBus.localePath, interface: SystemBus.localeInterface,
            method: "SetLocale",
            arguments: [SettingValue.strings(variables).argument, .boolean(true)]
        )
    }

    #else

    public static func connect(address: String? = nil) async throws -> SystemLocaleClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> [String]? { nil }

    public func setLanguage(_ name: String) async throws { throw SystemChangeFailure.unavailable }

    #endif

    /// The language among a locale's variables.
    public static func language(in variables: [String]) -> String? {
        variables.first { $0.hasPrefix("LANG=") }.map { String($0.dropFirst(5)) }
    }

    static func variables(_ variables: [String], language: String) -> [String] {
        // A list of languages to try would still be the old one's.
        ["LANG=" + language] + variables.filter { !$0.hasPrefix("LANG=") && !$0.hasPrefix("LANGUAGE=") }
    }
}
