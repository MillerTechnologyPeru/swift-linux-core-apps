//
//  InputSettings.swift
//  CoreApps
//

/// How the mouse, the touchpad and the keyboard work, as the settings
/// portal serves it under GNOME's keys.
///
/// ```swift
/// if appearance.input[.tapToClick] == true { … }
/// try await client.set(.tapToClick, to: false)
/// ```
///
/// A value is `nil` when the desktop doesn't have the setting, as one from
/// before it did.
public struct InputSettings: Hashable, Sendable {

    /// What was served, by namespace and then key.
    private var values: [String: [String: SettingValue]] = [:]

    public init() { }

    public subscript<Value: SettingRepresentable>(key: InputKey<Value>) -> Value? {
        get {
            values[key.namespace]?[key.name].flatMap(Value.init(settingValue:))
        }
        set {
            values[key.namespace, default: [:]][key.name] = newValue?.settingValue
        }
    }

    /// Whether the desktop has any of a namespace's settings.
    public func has(_ namespace: String) -> Bool {
        values[namespace]?.isEmpty == false
    }

    /// Takes a value the portal sent. Returns whether it's one of these
    /// and not what it was.
    @discardableResult
    mutating func apply(namespace: String, key: String, value: SettingValue) -> Bool {
        guard Self.namespaces.contains(namespace), values[namespace]?[key] != value else {
            return false
        }
        values[namespace, default: [:]][key] = value
        return true
    }

    public static let mouseNamespace = "org.gnome.desktop.peripherals.mouse"

    public static let touchpadNamespace = "org.gnome.desktop.peripherals.touchpad"

    public static let pointingStickNamespace = "org.gnome.desktop.peripherals.pointingstick"

    public static let keyboardNamespace = "org.gnome.desktop.peripherals.keyboard"

    public static let inputSourcesNamespace = "org.gnome.desktop.input-sources"

    /// The desktop's own, which only swift-linux-shell serves.
    public static let shortcutsNamespace = "org.pureswift.cacao.shortcuts"

    /// Every namespace a key is in, as `ReadAll` is asked for them.
    public static let namespaces = [
        mouseNamespace, touchpadNamespace, pointingStickNamespace, keyboardNamespace, inputSourcesNamespace,
        shortcutsNamespace,
    ]
}

/// A setting of the mouse, the touchpad or the keyboard, with its type.
public struct InputKey<Value: SettingRepresentable>: Hashable, Sendable {

    public let namespace: String

    public let name: String

    init(_ namespace: String, _ name: String) {
        self.namespace = namespace
        self.name = name
    }
}

// MARK: - Keys

public extension InputKey<Bool> {

    /// Whether each window has its own keyboard layout.
    static let layoutPerWindow = InputKey(InputSettings.inputSourcesNamespace, "per-window")

    /// Whether the right button is the main one, on mice and touchpads.
    static let leftHanded = InputKey(InputSettings.mouseNamespace, "left-handed")

    static let mouseScrollsNaturally = InputKey(InputSettings.mouseNamespace, "natural-scroll")

    static let touchpadScrollsNaturally = InputKey(InputSettings.touchpadNamespace, "natural-scroll")

    static let tapToClick = InputKey(InputSettings.touchpadNamespace, "tap-to-click")

    static let disabledWhileTyping = InputKey(InputSettings.touchpadNamespace, "disable-while-typing")

    /// Off with `edgeScrolling` on, and the other way around: turning one
    /// on turns the other off.
    static let twoFingerScrolling = InputKey(InputSettings.touchpadNamespace, "two-finger-scrolling-enabled")

    static let edgeScrolling = InputKey(InputSettings.touchpadNamespace, "edge-scrolling-enabled")

    static let keyRepeat = InputKey(InputSettings.keyboardNamespace, "repeat")
}

public extension InputKey<Double> {

    /// From -1 to 1, as the other speeds.
    static let mouseSpeed = InputKey(InputSettings.mouseNamespace, "speed")

    static let touchpadSpeed = InputKey(InputSettings.touchpadNamespace, "speed")

    static let pointingStickSpeed = InputKey(InputSettings.pointingStickNamespace, "speed")
}

public extension InputKey<PointerAcceleration> {

    static let mouseAcceleration = InputKey(InputSettings.mouseNamespace, "accel-profile")

    static let pointingStickAcceleration = InputKey(InputSettings.pointingStickNamespace, "accel-profile")
}

public extension InputKey<TouchpadUse> {

    static let touchpadUse = InputKey(InputSettings.touchpadNamespace, "send-events")
}

public extension InputKey<SecondaryClick> {

    static let secondaryClick = InputKey(InputSettings.touchpadNamespace, "click-method")
}

public extension InputKey<UInt32> {

    /// Milliseconds a key is held before it repeats.
    static let keyRepeatDelay = InputKey(InputSettings.keyboardNamespace, "delay")

    /// Milliseconds between repeats.
    static let keyRepeatInterval = InputKey(InputSettings.keyboardNamespace, "repeat-interval")
}

public extension InputKey<[InputSource]> {

    static let inputSources = InputKey(InputSettings.inputSourcesNamespace, "sources")
}

public extension InputKey<XKBOptions> {

    static let keyboardOptions = InputKey(InputSettings.inputSourcesNamespace, "xkb-options")
}

// MARK: - Values

/// What a setting's value is read as.
public protocol SettingRepresentable: Hashable, Sendable {

    /// The value, or `nil` when the portal sent one of another type or one
    /// this can't be.
    init?(settingValue: SettingValue)

    var settingValue: SettingValue { get }
}

public extension SettingRepresentable where Self: RawRepresentable<String> {

    init?(settingValue: SettingValue) {
        guard case let .string(name) = settingValue else { return nil }
        self.init(rawValue: name)
    }

    var settingValue: SettingValue { .string(rawValue) }
}

extension Bool: SettingRepresentable {

    public init?(settingValue: SettingValue) {
        guard case let .bool(value) = settingValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .bool(self) }
}

extension Double: SettingRepresentable {

    public init?(settingValue: SettingValue) {
        guard case let .double(value) = settingValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .double(self) }
}

extension UInt32: SettingRepresentable {

    public init?(settingValue: SettingValue) {
        guard case let .uint32(value) = settingValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .uint32(self) }
}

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

/// What a setting that's a list is a list of.
public protocol SettingElement: Hashable, Sendable {

    static func list(from value: SettingValue) -> [Self]?

    static func value(of list: [Self]) -> SettingValue
}

extension Array: SettingRepresentable where Element: SettingElement {

    public init?(settingValue: SettingValue) {
        guard let list = Element.list(from: settingValue) else { return nil }
        self = list
    }

    public var settingValue: SettingValue { Element.value(of: self) }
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
