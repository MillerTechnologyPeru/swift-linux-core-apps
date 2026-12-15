//
//  SettingsPane.swift
//  CoreApps
//

/// A pane of Settings: what the sidebar lists.
public enum SettingsPane: String, CaseIterable, Hashable, Sendable, Identifiable {

    case wifi
    case bluetooth
    case displays
    case mouse
    case keyboard
    case sound
    case power
    case appearance
    case defaultApps
    case about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .bluetooth: "Bluetooth"
        case .displays: "Displays"
        case .mouse: "Mouse & Touchpad"
        case .keyboard: "Keyboard"
        case .sound: "Sound"
        case .power: "Power"
        case .appearance: "Appearance"
        case .defaultApps: "Default Apps"
        case .about: "About"
        }
    }

    /// An SF Symbols name, which Cacao draws too.
    public var symbolName: String {
        switch self {
        case .wifi: "wifi"
        case .bluetooth: "antenna.radiowaves.left.and.right"
        case .displays: "display"
        case .mouse: "computermouse"
        case .keyboard: "keyboard"
        case .sound: "speaker.wave.2"
        case .power: "battery.100percent"
        case .appearance: "circle.lefthalf.filled"
        case .defaultApps: "square.grid.2x2"
        case .about: "info.circle"
        }
    }

    /// Whether the pane does anything yet. The others are listed so the
    /// sidebar has the shape it will, and say they aren't here yet.
    public var isAvailable: Bool {
        switch self {
        case .wifi, .bluetooth, .displays, .mouse, .keyboard, .power, .appearance, .about: true
        case .sound, .defaultApps: false
        }
    }

    /// What a pane will need, for one that isn't here yet.
    public var plannedService: String? {
        switch self {
        case .sound: "choosing outputs and inputs through PipeWire"
        case .defaultApps: "choosing apps for files and links through launch services"
        case .wifi, .bluetooth, .displays, .mouse, .keyboard, .power, .appearance, .about: nil
        }
    }

    /// What's in the pane, for finding it by what it changes.
    private var keywords: String {
        switch self {
        case .wifi: "wireless network internet password"
        case .bluetooth: "pair device headphones"
        case .displays: "screen monitor scale rotation resolution"
        case .mouse: "pointer cursor speed acceleration tap click scroll natural trackpad left-handed"
        case .keyboard: "layout language input source typing compose key repeat accents shortcuts keys"
        case .sound: "volume speakers output input microphone"
        case .power: "battery energy saver screen off lock idle"
        case .appearance: "dark light accent color contrast font icons cursor theme window buttons effects"
        case .defaultApps: "browser mail open with"
        case .about: "computer name version memory storage processor"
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
        ("Connections", [.wifi, .bluetooth]),
        ("Device", [.displays, .mouse, .keyboard, .sound, .power]),
        ("Personal", [.appearance, .defaultApps]),
        ("System", [.about]),
    ]
}
