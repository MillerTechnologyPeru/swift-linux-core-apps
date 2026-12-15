//
//  DesktopValues.swift
//  CoreApps
//

/// The desktop's settings that aren't how it looks, as the settings portal
/// serves them: under GNOME's names for those it has.
///
/// ```swift
/// if appearance.values[.tapToClick] == true { … }
/// try await client.set(.tapToClick, to: false)
/// ```
///
/// A value is `nil` when the desktop doesn't have the setting, as one from
/// before it did.
public struct DesktopValues: Hashable, Sendable {

    /// What was served, by namespace and then key.
    private var values: [String: [String: SettingValue]] = [:]

    public init() { }

    public subscript<Value: SettingRepresentable>(key: DesktopKey<Value>) -> Value? {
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

    public static let soundNamespace = "org.gnome.desktop.sound"

    /// Every namespace a key is in, as `ReadAll` is asked for them.
    public static let namespaces = [
        mouseNamespace, touchpadNamespace, pointingStickNamespace, keyboardNamespace, inputSourcesNamespace,
        shortcutsNamespace, soundNamespace, "org.pureswift.cacao.sound", nightLightNamespace,
        notificationsNamespace, appNotificationsNamespace, mediaNamespace, powerNamespace, backgroundNamespace,
        windowsNamespace, windowPreferencesNamespace, appSwitcherNamespace, interfaceNamespace,
        dockNamespace, effectsNamespace,
        languageNamespace, regionNamespace, proxyNamespace,
        proxyNamespace + ".http", proxyNamespace + ".https", proxyNamespace + ".socks",
    ]
}

/// One of the desktop's settings, with its type.
public struct DesktopKey<Value: SettingRepresentable>: Hashable, Sendable {

    public let namespace: String

    public let name: String

    init(_ namespace: String, _ name: String) {
        self.namespace = namespace
        self.name = name
    }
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

extension Int32: SettingRepresentable {

    public init?(settingValue: SettingValue) {
        guard case let .int32(value) = settingValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .int32(self) }
}

extension String: SettingRepresentable {

    public init?(settingValue: SettingValue) {
        guard case let .string(value) = settingValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .string(self) }
}

/// What a setting that's a list is a list of.
public protocol SettingElement: Hashable, Sendable {

    static func list(from value: SettingValue) -> [Self]?

    static func value(of list: [Self]) -> SettingValue
}

extension String: SettingElement {

    public static func list(from value: SettingValue) -> [String]? {
        guard case let .strings(list) = value else { return nil }
        return list
    }

    public static func value(of list: [String]) -> SettingValue { .strings(list) }
}

extension Array: SettingRepresentable where Element: SettingElement {

    public init?(settingValue: SettingValue) {
        guard let list = Element.list(from: settingValue) else { return nil }
        self = list
    }

    public var settingValue: SettingValue { Element.value(of: self) }
}
