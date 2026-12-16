//
//  PowerOptions.swift
//  CoreApps
//

import Foundation

public extension DesktopValues {

    static let powerNamespace = "org.gnome.settings-daemon.plugins.power"
}

public extension DesktopKey<Bool> {

    /// Whether the screens dim for a while before they turn off.
    static let dimsWhenIdle = DesktopKey(DesktopValues.powerNamespace, "idle-dim")

    /// Whether a battery that's low puts the computer in Low Power.
    static let savesPowerOnLowBattery = DesktopKey(DesktopValues.powerNamespace, "power-saver-profile-on-low-battery")

    /// Whether the menu bar says how full the battery is.
    static let showsBatteryPercentage = DesktopKey(DesktopValues.interfaceNamespace, "show-battery-percentage")
}

public extension DesktopKey<Int32> {

    /// Seconds without use until the computer sleeps.
    static let sleepDelayOnPower = DesktopKey(DesktopValues.powerNamespace, "sleep-inactive-ac-timeout")

    static let sleepDelayOnBattery = DesktopKey(DesktopValues.powerNamespace, "sleep-inactive-battery-timeout")
}

public extension DesktopKey<IdleAction> {

    static let idleActionOnPower = DesktopKey(DesktopValues.powerNamespace, "sleep-inactive-ac-type")

    static let idleActionOnBattery = DesktopKey(DesktopValues.powerNamespace, "sleep-inactive-battery-type")
}

public extension DesktopKey<PowerButtonAction> {

    static let powerButton = DesktopKey(DesktopValues.powerNamespace, "power-button-action")
}

/// What a computer left unused does in the end.
public enum IdleAction: String, SettingRepresentable {
    case nothing
    case suspend
}

/// What the power button does.
public enum PowerButtonAction: String, CaseIterable, SettingRepresentable, Identifiable {
    case interactive
    case suspend
    case nothing

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .interactive: "Ask to Shut Down"
        case .suspend: "Sleep"
        case .nothing: "Nothing"
        }
    }
}

public extension DesktopValues {

    /// Seconds without use until the computer sleeps; 0 for never.
    func sleepDelay(isOnBattery: Bool) -> UInt32 {
        guard self[isOnBattery ? .idleActionOnBattery : .idleActionOnPower] == .suspend else { return 0 }
        return UInt32(clamping: self[isOnBattery ? .sleepDelayOnBattery : .sleepDelayOnPower] ?? 0)
    }
}
