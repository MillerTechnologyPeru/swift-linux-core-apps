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

// MARK: - Brightness

/// A light whose brightness can be changed, as the kernel has it: a
/// built-in screen's, or the keyboard's.
public struct Backlight: Hashable, Sendable {

    /// The kernel's name for the kind, `backlight` or `leds`.
    public var subsystem: String

    public var name: String

    public var brightness: UInt32

    public var maximum: UInt32

    public init(subsystem: String, name: String, brightness: UInt32, maximum: UInt32) {
        self.subsystem = subsystem
        self.name = name
        self.brightness = brightness
        self.maximum = maximum
    }

    /// The built-in screen's. Where there are several ways to it, the
    /// firmware's knows the computer best, and the graphics card's least.
    public static func screen(in root: String = "/sys/class") -> Backlight? {
        names(in: root + "/backlight").compactMap { name -> (order: Int, light: Backlight)? in
            guard let light = Backlight(subsystem: "backlight", name: name, in: root) else { return nil }
            let kind = text(root + "/backlight/\(name)/type") ?? ""
            return (["firmware", "platform", "raw"].firstIndex(of: kind) ?? 3, light)
        }
        .min { ($0.order, $0.light.name) < ($1.order, $1.light.name) }?.light
    }

    public static func keyboard(in root: String = "/sys/class") -> Backlight? {
        names(in: root + "/leds").lazy
            .filter { $0.hasSuffix("kbd_backlight") }
            .compactMap { Backlight(subsystem: "leds", name: $0, in: root) }
            .first
    }

    private init?(subsystem: String, name: String, in root: String) {
        let folder = root + "/\(subsystem)/\(name)/"
        guard let maximum = Self.text(folder + "max_brightness").flatMap(UInt32.init), maximum > 0,
              let brightness = Self.text(folder + "brightness").flatMap(UInt32.init)
        else { return nil }
        self.init(subsystem: subsystem, name: name, brightness: min(brightness, maximum), maximum: maximum)
    }

    private static func names(in folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
    }

    private static func text(_ path: String) -> String? {
        (try? String(contentsOfFile: path, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// From 0 to 1. A screen's never goes out, which would leave nothing to
    /// turn it up again by.
    public var level: Double {
        get { Double(brightness) / Double(maximum) }
        set {
            let wanted = UInt32((min(max(newValue, 0), 1) * Double(maximum)).rounded())
            brightness = subsystem == "backlight" ? max(wanted, max(maximum / 100, 1)) : wanted
        }
    }
}
