//
//  AppNotifications.swift
//  CoreApps
//

public extension DesktopValues {

    static let notificationsNamespace = "org.gnome.desktop.notifications"

    /// The desktop's own, for each app's, which GNOME keeps where the
    /// portal doesn't serve.
    static let appNotificationsNamespace = "org.pureswift.cacao.notifications"
}

public extension DesktopKey<Bool> {

    /// Whether banners are shown; not, with Do Not Disturb.
    static let showsBanners = DesktopKey(DesktopValues.notificationsNamespace, "show-banners")

    static let notifiesOnLockScreen = DesktopKey(DesktopValues.notificationsNamespace, "show-in-lock-screen")
}

public extension DesktopKey<[String]> {

    /// The apps that have notified, by desktop entry, or by name for those
    /// with none.
    static let notifyingApps = DesktopKey(DesktopValues.notificationsNamespace, "application-children")
}

/// Something an app's notifications do or don't. Each is a list of the
/// apps it isn't as usual for.
public enum AppNotificationRule: String, CaseIterable, Hashable, Sendable, Identifiable {

    case shows, banners, sounds, lockScreen, lockScreenDetails

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .shows: "Notifications"
        case .banners: "Banners"
        case .sounds: "Sounds"
        case .lockScreen: "On the Lock Screen"
        case .lockScreenDetails: "What They Say on the Lock Screen"
        }
    }

    public var key: DesktopKey<[String]> {
        let name = switch self {
        case .shows: "off"
        case .banners: "without-banners"
        case .sounds: "without-sounds"
        case .lockScreen: "not-on-lock-screen"
        case .lockScreenDetails: "details-on-lock-screen"
        }
        return DesktopKey(DesktopValues.appNotificationsNamespace, name)
    }

    /// Whether it's so for an app that isn't in the list.
    var isUsual: Bool { self != .lockScreenDetails }
}

public extension DesktopValues {

    func isOn(_ rule: AppNotificationRule, for app: String) -> Bool {
        (self[rule.key]?.contains(app) ?? false) != rule.isUsual
    }

    /// The rule's list with an app as it's to be.
    func apps(_ rule: AppNotificationRule, setting isOn: Bool, for app: String) -> [String] {
        var apps = (self[rule.key] ?? []).filter { $0 != app }
        if isOn != rule.isUsual { apps.append(app) }
        return apps
    }

    /// Whether changing a rule does anything: not for an app that shows
    /// none, or where the lock screen has none.
    func isInEffect(_ rule: AppNotificationRule, for app: String) -> Bool {
        switch rule {
        case .shows: true
        case .banners, .sounds: isOn(.shows, for: app)
        case .lockScreen: isOn(.shows, for: app) && self[.notifiesOnLockScreen] != false
        case .lockScreenDetails: isInEffect(.lockScreen, for: app) && isOn(.lockScreen, for: app)
        }
    }
}
