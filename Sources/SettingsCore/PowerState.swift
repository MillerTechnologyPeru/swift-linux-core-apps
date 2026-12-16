//
//  PowerState.swift
//  CoreApps
//

import HardwareKit

/// What Settings says of the power HardwareKit reads.
public extension PowerMode {

    var title: String {
        switch self {
        case .powerSaver: "Low Power"
        case .balanced: "Balanced"
        case .performance: "High Performance"
        }
    }

    var detail: String {
        switch self {
        case .powerSaver: "Slower, and the battery lasts longer."
        case .balanced: "Fast when it's needed, and quiet otherwise."
        case .performance: "As fast as it goes, with more heat and fan."
        }
    }
}

public extension Battery {

    var levelTitle: String {
        "\(Int(percentage.rounded()))%"
    }

    /// What it's doing, with UPower's estimate when it has one.
    var statusTitle: String {
        switch charge {
        case .full:
            "Fully charged"
        case .charging:
            secondsToFull > 0 ? "Charging, \(Self.duration(secondsToFull)) until full" : "Charging"
        case .pendingCharge:
            "Plugged in, not charging"
        case .discharging, .pendingDischarge:
            secondsToEmpty > 0 ? "On battery, \(Self.duration(secondsToEmpty)) remaining" : "On battery"
        case .empty:
            "Empty"
        case .unknown:
            "On battery"
        }
    }

    /// An SF Symbols name for the level, to the nearest quarter, or for
    /// charging.
    var symbolName: String {
        if charge == .charging {
            return "battery.100percent.bolt"
        }
        switch percentage {
        case 87.5...: return "battery.100percent"
        case 62.5...: return "battery.75percent"
        case 37.5...: return "battery.50percent"
        case 12.5...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    /// Hours and minutes, as `2:05`.
    static func duration(_ seconds: Int64) -> String {
        let minutes = (seconds + 30) / 60
        let remainder = minutes % 60
        return "\(minutes / 60):\(remainder < 10 ? "0" : "")\(remainder)"
    }
}

public extension PowerState {

    /// What holds the computer back, in words, when something does while
    /// it's asked for its best.
    var degradedTitle: String? {
        guard activeMode == .performance else { return nil }
        switch degraded {
        case "":
            return nil
        case "lap-detected":
            return "Slowed while it's on a lap."
        case "high-operating-temperature":
            return "Slowed while it's too warm."
        default:
            return "Slowed for now."
        }
    }
}

public extension ChargeLimit {

    var detail: String {
        let stops = (1..<100).contains(end) ? "Charging stops at \(end)%" : "Charging stops before the battery is full"
        let starts = (1..<100).contains(start) ? " and starts again below \(start)%" : ""
        return stops + starts + ", which keeps the battery good for more years."
    }
}

public extension BatteryHealth {

    var title: String {
        "\(Int(capacity.rounded()))%"
    }

    var detail: String {
        let held = "It holds \(title) of what it did when it was new"
        guard let cycles else { return held + "." }
        return held + (cycles == 1 ? ", after 1 charge." : ", after \(cycles) charges.")
    }
}

// MARK: - Idleness

/// How long the computer waits, unused, before its screens turn off: the
/// desktop's `idle-delay`, in seconds, where 0 is never.
public enum ScreenOffDelay {

    /// The delays to choose from, in seconds.
    public static let delays: [UInt32] = [60, 120, 300, 600, 900, 1800, 3600, 0]

    /// The choices with the delay set now among them, whatever it is.
    public static func choices(current: UInt32?) -> [UInt32] {
        guard let current, !delays.contains(current) else {
            return delays
        }
        // Never stays last.
        return (delays.dropLast() + [current]).sorted() + [0]
    }

    public static func title(_ seconds: UInt32) -> String {
        if seconds == 0 {
            return "Never"
        }
        if seconds < 60 {
            return seconds == 1 ? "1 second" : "\(seconds) seconds"
        }
        if seconds % 3600 == 0 {
            return seconds == 3600 ? "1 hour" : "\(seconds / 3600) hours"
        }
        if seconds % 60 == 0 {
            return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes"
        }
        return "\(seconds / 60) min \(seconds % 60) s"
    }
}
