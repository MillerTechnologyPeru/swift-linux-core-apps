//
//  DesktopBus.swift
//  CoreApps
//

#if canImport(DBus)

import DBus

/// Where the desktop's settings are on the session bus.
///
/// The settings service's names are swift-linux-shell's, as its
/// `CacaoShellKit.ShellDBus` has them. They're written out here rather
/// than taken from that package, which would bring the shell's compositor
/// and its wlroots into the apps' build for a handful of strings.
public enum DesktopBus {

    // MARK: The settings portal

    /// xdg-desktop-portal, which apps read settings from.
    public static let portalName = DBusBusName(rawValue: "org.freedesktop.portal.Desktop")!

    /// The path the portal, and every portal backend, serves.
    public static let portalPath = DBusObjectPath(rawValue: "/org/freedesktop/portal/desktop")!

    public static let portalInterface = DBusInterface(rawValue: "org.freedesktop.portal.Settings")!

    /// The settings service, as the portal's backend for settings.
    public static let backendName = DBusBusName(rawValue: "org.freedesktop.impl.portal.desktop.cacao")!

    public static let backendInterface = DBusInterface(rawValue: "org.freedesktop.impl.portal.Settings")!

    public static let readAll = DBusMember(rawValue: "ReadAll")!

    public static let settingChanged = DBusMember(rawValue: "SettingChanged")!

    // MARK: The settings service

    /// The settings service, which keeps the settings and takes changes.
    public static let settingsName = DBusBusName(rawValue: "org.pureswift.Cacao.Settings")!

    public static let settingsPath = DBusObjectPath(rawValue: "/org/pureswift/Cacao/Settings")!

    public static let settingsInterface = DBusInterface(rawValue: "org.pureswift.Cacao.Settings1")!

    /// `Set(s namespace, s key, v value)`.
    public static let set = DBusMember(rawValue: "Set")!

    // MARK: The window server

    /// The window server, which arranges the screens.
    public static let windowServerName = DBusBusName(rawValue: "org.pureswift.Cacao.WindowServer")!

    public static let windowServerPath = DBusObjectPath(rawValue: "/org/pureswift/Cacao/WindowServer")!

    public static let windowServerInterface = DBusInterface(rawValue: "org.pureswift.Cacao.WindowServer1")!

    /// `GetScreens() -> a(ssiiudaddiiiiua(iiub)bbsub screens)`: each screen's
    /// connector, its maker and model, its width and height in pixels, the
    /// degrees it's turned clockwise, its scale, the scales it can have, and
    /// the one it has unless another is chosen. Then, from a later one, its
    /// corner among the screens and its size there, in points, how often it
    /// shows a picture in thousandths of a hertz, its modes, as width,
    /// height, rate and whether it's the one that suits it, whether it's on
    /// and whether it's the main one, the screen it shows the same as or an
    /// empty string, whether its rate can vary (0), doesn't (1) or does (2),
    /// and whether it can be warmed.
    public static let getScreens = DBusMember(rawValue: "GetScreens")!

    /// The signal with the same, when the screens change.
    public static let screensChanged = DBusMember(rawValue: "ScreensChanged")!

    /// `RotateScreen(s screen, u degrees)`.
    public static let rotateScreen = DBusMember(rawValue: "RotateScreen")!

    /// `ScaleScreen(s screen, d scale)`.
    public static let scaleScreen = DBusMember(rawValue: "ScaleScreen")!

    /// `SetScreenMode(s screen, i width, i height, u refresh)`.
    public static let setScreenMode = DBusMember(rawValue: "SetScreenMode")!

    /// `TurnScreen(s screen, b on)`.
    public static let turnScreen = DBusMember(rawValue: "TurnScreen")!

    /// `SetPrimaryScreen(s screen)`.
    public static let setPrimaryScreen = DBusMember(rawValue: "SetPrimaryScreen")!

    /// `MirrorScreen(s screen, s mirrored)`, or an empty string for none.
    public static let mirrorScreen = DBusMember(rawValue: "MirrorScreen")!

    /// `SetScreenVariableRefresh(s screen, b on)`.
    public static let setScreenVariableRefresh = DBusMember(rawValue: "SetScreenVariableRefresh")!

    /// `MoveScreens(a(sii) screens)`: each one's name and top left corner.
    public static let moveScreens = DBusMember(rawValue: "MoveScreens")!

    /// `RecordShortcut() -> s keys`: the next keys pressed, such as
    /// `<Super>t`, or an empty string for none.
    public static let recordShortcut = DBusMember(rawValue: "RecordShortcut")!

    /// `GetPointingDevices() -> as kinds`: those of `mouse`, `touchpad` and
    /// `pointing-stick` that are connected.
    public static let getPointingDevices = DBusMember(rawValue: "GetPointingDevices")!

    /// The signal with the same, when they change.
    public static let pointingDevicesChanged = DBusMember(rawValue: "PointingDevicesChanged")!
}

#endif
