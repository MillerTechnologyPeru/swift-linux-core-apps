//
//  NightLight.swift
//  CoreApps
//

import Foundation

public extension DesktopValues {

    static let nightLightNamespace = "org.gnome.settings-daemon.plugins.color"
}

public extension DesktopKey<Bool> {

    /// Whether the screens are warmer in the evening.
    static let nightLight = DesktopKey(DesktopValues.nightLightNamespace, "night-light-enabled")

    /// Whether that's from sunset to sunrise, in place of between two times.
    static let nightLightFollowsSun = DesktopKey(DesktopValues.nightLightNamespace, "night-light-schedule-automatic")
}

public extension DesktopKey<UInt32> {

    /// How warm it is, in kelvin: less is warmer.
    static let nightLightTemperature = DesktopKey(DesktopValues.nightLightNamespace, "night-light-temperature")
}

public extension DesktopKey<Double> {

    /// When it starts and ends otherwise, in hours since midnight.
    static let nightLightStart = DesktopKey(DesktopValues.nightLightNamespace, "night-light-schedule-from")

    static let nightLightEnd = DesktopKey(DesktopValues.nightLightNamespace, "night-light-schedule-to")
}

/// What Night Light's settings are in a control.
public enum NightLight {

    /// The warmths to choose from, in kelvin, as GNOME has them.
    public static let temperatures = 1700.0 ... 4700.0

    public static let defaultTemperature: UInt32 = 2700

    /// How warm a temperature is, from 0 to 1.
    public static func warmth(_ temperature: UInt32) -> Double {
        let value = min(max(Double(temperature), temperatures.lowerBound), temperatures.upperBound)
        return (temperatures.upperBound - value) / (temperatures.upperBound - temperatures.lowerBound)
    }

    public static func temperature(_ warmth: Double) -> UInt32 {
        let warmth = min(max(warmth, 0), 1)
        return UInt32((temperatures.upperBound - warmth * (temperatures.upperBound - temperatures.lowerBound)).rounded())
    }

    /// The time of a day that's some hours since midnight, and back.
    public static func date(hours: Double, calendar: Calendar = .current, now: Date = Date()) -> Date {
        let minutes = Int((hours * 60).rounded()) % (24 * 60)
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now) ?? now
    }

    public static func hours(_ date: Date, calendar: Calendar = .current) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }
}
