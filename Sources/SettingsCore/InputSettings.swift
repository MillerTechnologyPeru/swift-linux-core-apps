//
//  InputSettings.swift
//  CoreApps
//
//  The settings of the mouse, the touchpad and the keyboard.
//

// MARK: - Keys

public extension DesktopKey<Bool> {

    /// Whether each window has its own keyboard layout.
    static let layoutPerWindow = DesktopKey(DesktopValues.inputSourcesNamespace, "per-window")

    /// Whether the right button is the main one, on mice and touchpads.
    static let leftHanded = DesktopKey(DesktopValues.mouseNamespace, "left-handed")

    static let mouseScrollsNaturally = DesktopKey(DesktopValues.mouseNamespace, "natural-scroll")

    static let touchpadScrollsNaturally = DesktopKey(DesktopValues.touchpadNamespace, "natural-scroll")

    static let tapToClick = DesktopKey(DesktopValues.touchpadNamespace, "tap-to-click")

    static let disabledWhileTyping = DesktopKey(DesktopValues.touchpadNamespace, "disable-while-typing")

    /// Off with `edgeScrolling` on, and the other way around: turning one
    /// on turns the other off.
    static let twoFingerScrolling = DesktopKey(DesktopValues.touchpadNamespace, "two-finger-scrolling-enabled")

    static let edgeScrolling = DesktopKey(DesktopValues.touchpadNamespace, "edge-scrolling-enabled")

    static let keyRepeat = DesktopKey(DesktopValues.keyboardNamespace, "repeat")
}

public extension DesktopKey<Double> {

    /// From -1 to 1, as the other speeds.
    static let mouseSpeed = DesktopKey(DesktopValues.mouseNamespace, "speed")

    static let touchpadSpeed = DesktopKey(DesktopValues.touchpadNamespace, "speed")

    static let pointingStickSpeed = DesktopKey(DesktopValues.pointingStickNamespace, "speed")
}

public extension DesktopKey<PointerAcceleration> {

    static let mouseAcceleration = DesktopKey(DesktopValues.mouseNamespace, "accel-profile")

    static let pointingStickAcceleration = DesktopKey(DesktopValues.pointingStickNamespace, "accel-profile")
}

public extension DesktopKey<TouchpadUse> {

    static let touchpadUse = DesktopKey(DesktopValues.touchpadNamespace, "send-events")
}

public extension DesktopKey<SecondaryClick> {

    static let secondaryClick = DesktopKey(DesktopValues.touchpadNamespace, "click-method")
}

public extension DesktopKey<UInt32> {

    /// Milliseconds a key is held before it repeats.
    static let keyRepeatDelay = DesktopKey(DesktopValues.keyboardNamespace, "delay")

    /// Milliseconds between repeats.
    static let keyRepeatInterval = DesktopKey(DesktopValues.keyboardNamespace, "repeat-interval")
}

public extension DesktopKey<[InputSource]> {

    static let inputSources = DesktopKey(DesktopValues.inputSourcesNamespace, "sources")
}

public extension DesktopKey<XKBOptions> {

    static let keyboardOptions = DesktopKey(DesktopValues.inputSourcesNamespace, "xkb-options")
}

// MARK: - Values

/// Whether the pointer goes further the faster a device moves.
public enum PointerAcceleration: String, CaseIterable, SettingRepresentable {

    /// As the device has it, which is on for a mouse.
    case automatic = "default"

    case off = "flat"

    case on = "adaptive"

    public var isOn: Bool { self != .off }
}

/// When the touchpad works.
public enum TouchpadUse: String, CaseIterable, SettingRepresentable {

    case always = "enabled"

    case withoutMouse = "disabled-on-external-mouse"

    case never = "disabled"

    public var title: String {
        switch self {
        case .always: "On"
        case .withoutMouse: "Off with a Mouse"
        case .never: "Off"
        }
    }
}

/// What's a secondary click on a touchpad that's pressed.
public enum SecondaryClick: String, CaseIterable, SettingRepresentable {

    case fingers = "fingers"

    case areas = "areas"

    case automatic = "default"

    case none = "none"

    public var title: String {
        switch self {
        case .fingers: "Press with Two Fingers"
        case .areas: "Press in the Corner"
        case .automatic: "Automatic"
        case .none: "Off"
        }
    }
}

/// Something typed with: an XKB layout, or an input method.
public struct InputSource: Hashable, Sendable {

    /// `xkb` for a layout.
    public var kind: String

    /// A layout's name, with its variant after a `+`, such as
    /// `de+nodeadkeys`.
    public var name: String

    public init(kind: String = "xkb", name: String) {
        self.kind = kind
        self.name = name
    }
}

extension InputSource: SettingElement {

    public static func list(from value: SettingValue) -> [InputSource]? {
        guard case let .stringPairs(pairs) = value else { return nil }
        return pairs.map { InputSource(kind: $0.first, name: $0.second) }
    }

    public static func value(of list: [InputSource]) -> SettingValue {
        .stringPairs(list.map { .init($0.kind, $0.name) })
    }
}

/// XKB's options, such as `compose:ralt`. Those of a group, the part
/// before the colon, are choices for the same thing.
public struct XKBOptions: SettingRepresentable {

    public var options: [String]

    public init(_ options: [String] = []) {
        self.options = options
    }

    public init?(settingValue: SettingValue) {
        guard case let .strings(options) = settingValue else { return nil }
        self.options = options
    }

    public var settingValue: SettingValue { .strings(options) }

    /// A group's option, without the group: `ralt` for `compose`. Setting
    /// it leaves the other groups' alone.
    public subscript(group group: String) -> String? {
        get {
            options.last { $0.hasPrefix(group + ":") }.map { String($0.dropFirst(group.count + 1)) }
        }
        set {
            options.removeAll { $0.hasPrefix(group + ":") }
            if let newValue {
                options.append(group + ":" + newValue)
            }
        }
    }
}
