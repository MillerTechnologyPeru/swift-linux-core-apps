//
//  ClockSettings.swift
//  CoreApps
//

import Foundation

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
