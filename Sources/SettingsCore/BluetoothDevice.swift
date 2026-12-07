//
//  BluetoothDevice.swift
//  CoreApps
//

/// A Bluetooth device, as BlueZ describes it: one paired with the
/// computer, or one it hears nearby.
public struct BluetoothDevice: Identifiable, Hashable, Sendable {

    /// Its object path.
    public var path: String

    /// The name the user gave it, or its own; empty when it says none.
    public var name: String

    public var address: String

    public var isPaired: Bool

    public var isConnected: Bool

    /// What kind of device it is, as an icon name such as `input-mouse`,
    /// or empty.
    public var icon: String

    /// The charge of its battery, from 0 to 100, where it says.
    public var battery: UInt8?

    /// How loudly it's heard, in dBm, while the computer is looking.
    public var signal: Int16?

    public var id: String { path }

    public init(
        path: String,
        name: String,
        address: String = "",
        isPaired: Bool = false,
        isConnected: Bool = false,
        icon: String = "",
        battery: UInt8? = nil,
        signal: Int16? = nil
    ) {
        self.path = path
        self.name = name
        self.address = address
        self.isPaired = isPaired
        self.isConnected = isConnected
        self.icon = icon
        self.battery = battery
        self.signal = signal
    }

    /// What to call it: its name, or its address when it has none.
    public var title: String {
        if !name.isEmpty {
            return name
        }
        return address.isEmpty ? "Device" : address
    }

    /// What kind of device it is, in words, where BlueZ says.
    public var kind: String? {
        switch icon {
        case "input-mouse": "Mouse"
        case "input-keyboard": "Keyboard"
        case "input-gaming": "Game Controller"
        case "input-tablet": "Tablet"
        case "audio-headset", "audio-headphones": "Headphones"
        case "audio-card", "audio-speakers": "Speaker"
        case "phone": "Phone"
        case "computer": "Computer"
        case "camera-photo", "camera-video": "Camera"
        case "printer": "Printer"
        case "video-display": "Display"
        default: nil
        }
    }

    /// What the row says under the name.
    public var detail: String {
        var parts: [String] = []
        if let kind {
            parts.append(kind)
        }
        if isPaired {
            parts.append(isConnected ? "Connected" : "Not Connected")
            if isConnected, let battery {
                parts.append("\(battery)%")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// An SF Symbols name for its kind, which Cacao draws too.
    public var symbolName: String {
        switch icon {
        case "input-mouse": "computermouse"
        case "input-keyboard": "keyboard"
        case "input-gaming": "gamecontroller"
        case "input-tablet": "ipad"
        case "audio-headset", "audio-headphones": "headphones"
        case "audio-card", "audio-speakers": "hifispeaker"
        case "phone": "iphone"
        case "computer": "laptopcomputer"
        case "camera-photo", "camera-video": "camera"
        case "printer": "printer"
        case "video-display": "tv"
        default: "dot.radiowaves.left.and.right"
        }
    }
}

/// The computer's Bluetooth: whether it has any, whether it's on, and the
/// devices it knows.
public struct BluetoothState: Hashable, Sendable {

    /// Whether BlueZ is running.
    public var hasService = false

    /// The first adapter's object path, which is the one that's switched.
    /// Nil without an adapter.
    public var adapter: String?

    /// The adapter's name, which is what other devices see.
    public var name = ""

    public var isPowered = false

    /// Whether the computer is looking for devices.
    public var isDiscovering = false

    /// Every device BlueZ lists, paired or only heard.
    public var devices: [BluetoothDevice] = []

    public init() { }

    public init(
        adapter: String?,
        name: String = "",
        isPowered: Bool = false,
        isDiscovering: Bool = false,
        devices: [BluetoothDevice] = []
    ) {
        hasService = true
        self.adapter = adapter
        self.name = name
        self.isPowered = isPowered
        self.isDiscovering = isDiscovering
        self.devices = devices
    }

    /// The paired devices: the connected first, then by name.
    public var paired: [BluetoothDevice] {
        devices.filter(\.isPaired).sorted {
            if $0.isConnected != $1.isConnected {
                return $0.isConnected
            }
            if $0.title.lowercased() != $1.title.lowercased() {
                return $0.title.lowercased() < $1.title.lowercased()
            }
            return $0.path < $1.path
        }
    }

    /// The devices heard that aren't paired and say their names: the ones
    /// to pair with, the loudest first. One with only an address is most
    /// often something that isn't for pairing.
    public var nearby: [BluetoothDevice] {
        devices.filter { !$0.isPaired && !$0.name.isEmpty }.sorted {
            let first = $0.signal ?? .min, second = $1.signal ?? .min
            if first != second {
                return first > second
            }
            if $0.name.lowercased() != $1.name.lowercased() {
                return $0.name.lowercased() < $1.name.lowercased()
            }
            return $0.path < $1.path
        }
    }

    /// Why there's nothing to show, when there isn't.
    public var note: String? {
        if !hasService {
            return "BlueZ isn't running, so there's no Bluetooth to show."
        }
        if adapter == nil {
            return "This computer has no Bluetooth."
        }
        return nil
    }
}

// MARK: - Pairing

/// What pairing with a device asks of the user, as BlueZ asks its agent.
public struct BluetoothPairingPrompt: Identifiable, Hashable, Sendable {

    public enum Kind: Hashable, Sendable {

        /// Both show this code: is it the same?
        case confirm(code: String)

        /// Type this code on the device. There's nothing to answer.
        case display(code: String)

        /// The device has a PIN to type here, such as `0000`.
        case enterPIN

        /// The device shows six digits to type here.
        case enterPasskey

        /// The device wants to pair, with no code.
        case authorize
    }

    public var id: Int

    /// The device's object path.
    public var device: String

    public var kind: Kind

    public init(id: Int, device: String, kind: Kind) {
        self.id = id
        self.device = device
        self.kind = kind
    }

    /// Whether the user has something to type.
    public var asksForText: Bool {
        kind == .enterPIN || kind == .enterPasskey
    }

    /// Whether there's anything to answer but stopping.
    public var asksForAnswer: Bool {
        if case .display = kind {
            return false
        }
        return true
    }

    /// What to say, for a device by its name.
    public func message(deviceName: String) -> String {
        switch kind {
        case let .confirm(code):
            "Check that \(deviceName) shows \(code)."
        case let .display(code):
            "Type \(code) on \(deviceName), then press Return on it."
        case .enterPIN:
            "Type the PIN for \(deviceName). Many devices use 0000 or 1234."
        case .enterPasskey:
            "Type the six digits \(deviceName) shows."
        case .authorize:
            "\(deviceName) wants to pair with this computer."
        }
    }

    /// A passkey as it's shown: six digits, with zeros in front.
    public static func code(passkey: UInt32) -> String {
        let digits = String(passkey % 1_000_000)
        return String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }

    /// The passkey typed text names: up to six digits and nothing else.
    public static func passkey(_ text: String) -> UInt32? {
        let digits = text.filter { !$0.isWhitespace }
        guard !digits.isEmpty, digits.count <= 6, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return UInt32(digits)
    }
}

/// What the user says to a pairing prompt.
public enum BluetoothPairingAnswer: Hashable, Sendable {

    /// Yes: the codes match, or the device may pair.
    case accept

    /// The PIN or passkey typed.
    case text(String)

    case reject
}
