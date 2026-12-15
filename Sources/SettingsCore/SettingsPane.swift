//
//  SettingsPane.swift
//  CoreApps
//

/// A pane of Settings: what the sidebar lists.
public enum SettingsPane: String, CaseIterable, Hashable, Sendable, Identifiable {

    case wifi
    case network
    case bluetooth
    case displays
    case mouse
    case keyboard
    case sound
    case power
    case multitasking
    case notifications
    case appearance
    case apps
    case clock
    case language
    case users
    case secureShell
    case about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .network: "Network"
        case .bluetooth: "Bluetooth"
        case .displays: "Displays"
        case .mouse: "Mouse & Touchpad"
        case .keyboard: "Keyboard"
        case .sound: "Sound"
        case .power: "Power"
        case .multitasking: "Multitasking"
        case .appearance: "Appearance"
        case .notifications: "Notifications"
        case .apps: "Apps"
        case .clock: "Date & Time"
        case .language: "Language & Region"
        case .users: "Users"
        case .secureShell: "Secure Shell"
        case .about: "About"
        }
    }

    /// An SF Symbols name, which Cacao draws too.
    public var symbolName: String {
        switch self {
        case .wifi: "wifi"
        case .network: "arrow.left.arrow.right"
        case .bluetooth: "antenna.radiowaves.left.and.right"
        case .displays: "display"
        case .mouse: "computermouse"
        case .keyboard: "keyboard"
        case .sound: "speaker.wave.2"
        case .power: "battery.100percent"
        case .multitasking: "rectangle.on.rectangle"
        case .appearance: "circle.lefthalf.filled"
        case .notifications: "bell"
        case .apps: "square.grid.2x2"
        case .clock: "clock"
        case .language: "globe"
        case .users: "person.2"
        case .secureShell: "terminal"
        case .about: "info.circle"
        }
    }

    /// What's in the pane, for finding it by what it changes.
    private var keywords: String {
        switch self {
        case .wifi: "wireless network internet password hotspot hidden share qr"
        case .network: "wired ethernet cable vpn wireguard openvpn proxy ip address dns internet"
        case .bluetooth: "pair device headphones"
        case .displays: "screen monitor scale rotation resolution"
        case .mouse: "pointer cursor speed acceleration tap click scroll natural trackpad left-handed"
        case .keyboard: "layout language input source typing compose key repeat accents shortcuts keys"
        case .sound: "volume speakers headphones output input microphone balance alert mute apps"
        case .power: "battery energy saver screen off lock idle sleep suspend brightness dim charge limit button percentage"
        case .multitasking: "spaces workspaces hot corner tile windows edges command-tab app switching dock hide"
        case .appearance: "dark light accent color contrast font icons cursor theme window buttons effects blur wallpaper background picture"
        case .notifications: "do not disturb banners alerts lock screen"
        case .apps: "default browser mail open with permissions camera microphone location storage removable media disk usb card"
        case .clock: "timezone zone hour 24-hour seconds weekday menu bar ntp network"
        case .language: "locale formats translation country numbers currency"
        case .users: "accounts password login administrator picture people name phone number"
        case .secureShell: "ssh remote login terminal server sshd network"
        case .about: "computer name version memory storage processor software update"
        }
    }

    /// Whether every word typed is in the pane's title or its keywords.
    public func matches(_ query: String) -> Bool {
        let text = (title + " " + keywords).lowercased()
        return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) }
    }

    /// The sidebar's groups with the panes that match what's typed, and
    /// those with none left out.
    public static func groups(matching query: String) -> [(title: String, panes: [SettingsPane])] {
        groups.compactMap { group in
            let panes = group.panes.filter { $0.matches(query) }
            return panes.isEmpty ? nil : (group.title, panes)
        }
    }

    /// The sidebar's groups, in order.
    public static let groups: [(title: String, panes: [SettingsPane])] = [
        ("Connections", [.wifi, .network, .bluetooth]),
        ("Device", [.displays, .mouse, .keyboard, .sound, .power]),
        ("Personal", [.appearance, .multitasking, .notifications, .apps]),
        ("System", [.clock, .language, .users, .secureShell, .about]),
    ]
}
