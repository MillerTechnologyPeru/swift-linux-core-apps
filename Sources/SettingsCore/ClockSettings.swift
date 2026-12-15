//
//  ClockSettings.swift
//  CoreApps
//

import Foundation
#if canImport(DBus)
import DBus
#endif

public extension DesktopKey<ClockFormat> {

    /// How the desktop and GTK apps count hours.
    static let clockFormat = DesktopKey(DesktopValues.interfaceNamespace, "clock-format")
}

public extension DesktopKey<Bool> {

    /// What the menu bar's clock has beside the time.
    static let clockShowsWeekday = DesktopKey(DesktopValues.interfaceNamespace, "clock-show-weekday")

    static let clockShowsDate = DesktopKey(DesktopValues.interfaceNamespace, "clock-show-date")

    static let clockShowsSeconds = DesktopKey(DesktopValues.interfaceNamespace, "clock-show-seconds")
}

public enum ClockFormat: String, CaseIterable, SettingRepresentable {
    case twelveHour = "12h"
    case twentyFourHour = "24h"
}

// MARK: - Time zones

/// Where a time zone is, by the name the world's time zones are listed
/// under, such as `America/Argentina/Buenos_Aires`.
public struct TimeZoneChoice: Hashable, Sendable, Identifiable {

    public let id: String

    public init(id: String) {
        self.id = id
    }

    /// The place it's named after.
    public var city: String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    /// What the place is in, if the name says.
    public var area: String {
        id.split(separator: "/").dropLast().joined(separator: ", ").replacingOccurrences(of: "_", with: " ")
    }

    /// Its hours from Greenwich at a moment, as `GMT+5:30`.
    public func offset(at date: Date = Date()) -> String {
        guard let zone = TimeZone(identifier: id) else { return "" }
        let minutes = zone.secondsFromGMT(for: date) / 60
        guard minutes != 0 else { return "GMT" }
        let rest = abs(minutes) % 60
        return "GMT" + (minutes < 0 ? "−" : "+") + "\(abs(minutes) / 60)" + (rest == 0 ? "" : ":" + (rest < 10 ? "0" : "") + "\(rest)")
    }

    /// What the list offers of the system's names: places, and UTC, without
    /// the old names for countries and the abbreviations.
    public static func choices(_ names: [String]) -> [TimeZoneChoice] {
        let areas: Set = ["Africa", "America", "Antarctica", "Arctic", "Asia", "Atlantic", "Australia", "Europe", "Indian", "Pacific"]
        return names
            .filter { name in name == "UTC" || areas.contains(String(name.prefix { $0 != "/" })) && name.contains("/") }
            .map(TimeZoneChoice.init)
            .sorted { ($0.city, $0.id) < ($1.city, $1.id) }
    }

    public func matches(_ query: String) -> Bool {
        let text = (city + " " + area + " " + offset()).lowercased()
        return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) }
    }
}

// MARK: - The computer's clock

/// The computer's clock, as timedate1 has it.
public struct ComputerClock: Hashable, Sendable {

    public var timeZone: String

    /// Whether it's set from the network, and whether it can be.
    public var isAutomatic: Bool

    public var canBeAutomatic: Bool

    public init(timeZone: String, isAutomatic: Bool = false, canBeAutomatic: Bool = false) {
        self.timeZone = timeZone
        self.isAutomatic = isAutomatic
        self.canBeAutomatic = canBeAutomatic
    }
}

/// The computer's clock and time zone on the system bus, through systemd's
/// timedate1 or one that does as it does.
public final class ClockClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    public static func connect(address: String? = nil) async throws -> ClockClient {
        ClockClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    /// The clock now, or `nil` when the service isn't there.
    public func read() async -> ComputerClock? {
        guard let properties = try? await connection.getAllProperties(
            destination: SystemBus.timedateName, path: SystemBus.timedatePath, interface: SystemBus.timedateInterface
        ), let timeZone = properties["Timezone"]?.stringValue else { return nil }
        return ComputerClock(
            timeZone: timeZone.isEmpty ? "UTC" : timeZone,
            isAutomatic: properties["NTP"] == .boolean(true),
            canBeAutomatic: properties["CanNTP"] == .boolean(true)
        )
    }

    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            .propertiesChanged(path: SystemBus.timedatePath),
        ])
    }

    /// The names of the time zones the system has.
    public func timeZones() async -> [String] {
        let reply = try? await connection.callMethod(
            destination: SystemBus.timedateName, path: SystemBus.timedatePath, interface: SystemBus.timedateInterface,
            method: DBusMember(rawValue: "ListTimezones")!
        )
        guard case let .array(names)? = reply?.first, !names.isEmpty else { return TimeZone.knownTimeZoneIdentifiers }
        return names.compactMap(\.stringValue)
    }

    public func setTimeZone(_ name: String) async throws {
        try await call("SetTimezone", [.string(name), .boolean(true)])
    }

    public func setAutomatic(_ isOn: Bool) async throws {
        try await call("SetNTP", [.boolean(isOn), .boolean(true)])
    }

    /// Sets the clock, which it lets be only while it isn't automatic.
    public func setTime(_ date: Date) async throws {
        let microseconds = Int64((date.timeIntervalSince1970 * 1_000_000).rounded())
        try await call("SetTime", [.int64(microseconds), .boolean(false), .boolean(true)])
    }

    private func call(_ method: String, _ arguments: [DBusMessageArgument]) async throws {
        try await connection.callAsking(
            destination: SystemBus.timedateName, path: SystemBus.timedatePath, interface: SystemBus.timedateInterface,
            method: method, arguments: arguments
        )
    }

    #else

    public static func connect(address: String? = nil) async throws -> ClockClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> ComputerClock? { nil }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func timeZones() async -> [String] { TimeZone.knownTimeZoneIdentifiers }

    public func setTimeZone(_ name: String) async throws { throw SystemChangeFailure.unavailable }

    public func setAutomatic(_ isOn: Bool) async throws { throw SystemChangeFailure.unavailable }

    public func setTime(_ date: Date) async throws { throw SystemChangeFailure.unavailable }

    #endif
}
