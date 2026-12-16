//
//  KeyboardShortcuts.swift
//  CoreApps
//

/// One of the desktop's own actions with a keyboard shortcut.
public enum ShortcutAction: String, CaseIterable, Hashable, Sendable, Identifiable {

    case showApps = "show-apps"
    case showWindows = "show-windows"
    case showAppWindows = "show-app-windows"
    case showDesktop = "show-desktop"
    case previousSpace = "previous-space"
    case nextSpace = "next-space"
    case moveToPreviousSpace = "move-to-previous-space"
    case moveToNextSpace = "move-to-next-space"
    case nextKeyboardLayout = "next-keyboard-layout"
    case lockScreen = "lock-screen"
    case logOut = "log-out"
    case logOutNow = "log-out-now"
    case forceQuit = "force-quit"
    case screenshot
    case screenshotScreen = "screenshot-screen"
    case screenshotScreenToClipboard = "screenshot-screen-to-clipboard"
    case screenshotArea = "screenshot-area"
    case screenshotAreaToClipboard = "screenshot-area-to-clipboard"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .showApps: "Show All Apps"
        case .showWindows: "Show All Windows"
        case .showAppWindows: "Show the App's Windows"
        case .showDesktop: "Show the Desktop"
        case .previousSpace: "Previous Space"
        case .nextSpace: "Next Space"
        case .moveToPreviousSpace: "Move Window to Previous Space"
        case .moveToNextSpace: "Move Window to Next Space"
        case .nextKeyboardLayout: "Next Keyboard Layout"
        case .lockScreen: "Lock Screen"
        case .logOut: "Log Out…"
        case .logOutNow: "Log Out without Asking"
        case .forceQuit: "Force Quit…"
        case .screenshot: "Screenshot Toolbar"
        case .screenshotScreen: "Save a Picture of the Screen"
        case .screenshotScreenToClipboard: "Copy a Picture of the Screen"
        case .screenshotArea: "Save a Picture of an Area"
        case .screenshotAreaToClipboard: "Copy a Picture of an Area"
        }
    }

    public static let groups: [(title: String, actions: [ShortcutAction])] = [
        ("Apps and Windows", [.showApps, .showWindows, .showAppWindows, .showDesktop]),
        ("Spaces", [.previousSpace, .nextSpace, .moveToPreviousSpace, .moveToNextSpace]),
        ("Keyboard", [.nextKeyboardLayout]),
        ("System", [.lockScreen, .logOut, .logOutNow, .forceQuit]),
        ("Screenshots", [
            .screenshot, .screenshotScreen, .screenshotScreenToClipboard,
            .screenshotArea, .screenshotAreaToClipboard,
        ]),
    ]
}

/// The keys of a shortcut, as the settings have them: `<Super><Shift>q`.
public struct ShortcutKeys: Hashable, Sendable {

    public var setting: String

    public init(_ setting: String) {
        self.setting = setting
    }

    /// The keys in words, such as "Shift-Super-Q".
    public var title: String {
        var names: [String] = []
        var rest = Substring(setting)
        while rest.first == "<", let end = rest.firstIndex(of: ">") {
            names.append(String(rest[rest.index(after: rest.startIndex)..<end]))
            rest = rest[rest.index(after: end)...]
        }
        let key = String(rest)
        names.append(Self.keyTitles[key] ?? (key.count == 1 ? key.uppercased() : key.hasPrefix("XF86") ? String(key.dropFirst(4)) : key))
        return names.joined(separator: "-")
    }

    /// XKB's names for keys that people call something else.
    private static let keyTitles = [
        "space": "Space", "Return": "Return", "BackSpace": "Backspace", "ISO_Left_Tab": "Tab",
        "Prior": "Page Up", "Next": "Page Down", "minus": "Minus", "equal": "Equals", "plus": "Plus",
        "comma": "Comma", "period": "Period", "slash": "Slash", "backslash": "Backslash",
        "semicolon": "Semicolon", "apostrophe": "Quote", "grave": "Backtick",
        "bracketleft": "Left Bracket", "bracketright": "Right Bracket",
        "Print": "Print Screen",
    ]
}

/// One of the user's own shortcuts, which runs a command.
public struct CustomShortcut: Hashable, Sendable {

    public var name: String

    public var command: String

    public var keys: ShortcutKeys

    public init(name: String, command: String, keys: ShortcutKeys) {
        self.name = name
        self.command = command
        self.keys = keys
    }
}

extension CustomShortcut: SettingElement {

    public static func list(from value: SettingValue) -> [CustomShortcut]? {
        guard case let .stringTriples(triples) = value else { return nil }
        return triples.map { CustomShortcut(name: $0.first, command: $0.second, keys: ShortcutKeys($0.third)) }
    }

    public static func value(of list: [CustomShortcut]) -> SettingValue {
        .stringTriples(list.map { .init($0.name, $0.command, $0.keys.setting) })
    }
}

extension ShortcutKeys: SettingElement {

    public static func list(from value: SettingValue) -> [ShortcutKeys]? {
        guard case let .strings(list) = value else { return nil }
        return list.map(ShortcutKeys.init)
    }

    public static func value(of list: [ShortcutKeys]) -> SettingValue {
        .strings(list.map(\.setting))
    }
}

public extension DesktopKey<[ShortcutKeys]> {

    static func shortcut(_ action: ShortcutAction) -> DesktopKey {
        DesktopKey(DesktopValues.shortcutsNamespace, action.rawValue)
    }
}

public extension DesktopKey<[CustomShortcut]> {

    static let customShortcuts = DesktopKey(DesktopValues.shortcutsNamespace, "custom")
}

public extension [ShortcutKeys] {

    /// What's set for an action to go back to the desktop's own keys.
    static var desktopsOwn: [ShortcutKeys] { [ShortcutKeys("default")] }
}

/// What has some keys already.
public enum ShortcutOwner: Hashable, Sendable {

    case action(ShortcutAction)

    /// By its place in the list.
    case custom(Int, name: String)

    public var title: String {
        switch self {
        case let .action(action): action.title
        case let .custom(_, name): name
        }
    }
}

public extension DesktopValues {

    /// What has these keys now, so they aren't given to two things.
    func owner(of keys: ShortcutKeys) -> ShortcutOwner? {
        for action in ShortcutAction.allCases where self[.shortcut(action)]?.contains(keys) == true {
            return .action(action)
        }
        for (index, custom) in (self[.customShortcuts] ?? []).enumerated() where custom.keys == keys {
            return .custom(index, name: custom.name)
        }
        return nil
    }
}
