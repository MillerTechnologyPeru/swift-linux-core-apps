//
//  WiFiNetwork.swift
//  CoreApps
//

/// A Wi-Fi network in range, as NetworkManager's access points describe
/// it: every access point with one name is one network.
public struct WiFiNetwork: Identifiable, Hashable, Sendable {

    /// What it takes to join.
    public enum Security: Hashable, Sendable {

        /// Nothing.
        case open

        /// A password, WPA or WPA2.
        case password

        /// A password, WPA3.
        case sae

        /// Something Settings can't ask for: a name and a password from
        /// an organization, or WEP.
        case other
    }

    /// The network's name.
    public var ssid: String

    /// The signal of its strongest access point, from 0 to 100.
    public var strength: UInt8

    public var security: Security

    /// Whether the computer is on it.
    public var isActive: Bool

    /// Its strongest access point's object path, and that of the device
    /// that hears it.
    public var accessPoint: String

    public var device: String

    /// The object path of the connection saved for it, when it's been
    /// joined before.
    public var saved: String?

    public var id: String { ssid }

    public init(
        ssid: String,
        strength: UInt8,
        security: Security,
        isActive: Bool = false,
        accessPoint: String = "/",
        device: String = "/",
        saved: String? = nil
    ) {
        self.ssid = ssid
        self.strength = strength
        self.security = security
        self.isActive = isActive
        self.accessPoint = accessPoint
        self.device = device
        self.saved = saved
    }

    /// Whether joining needs a password that isn't saved.
    public var needsPassword: Bool {
        saved == nil && (security == .password || security == .sae)
    }

    /// Whether Settings can join it.
    public var canJoin: Bool {
        saved != nil || security != .other
    }

    /// Whether it asks for anything to join.
    public var isSecured: Bool {
        security != .open
    }

    /// The signal in words.
    public var signalTitle: String {
        switch strength {
        case 67...: "Strong"
        case 34...: "Fair"
        default: "Weak"
        }
    }

    /// What the row says under the name.
    public var detail: String {
        var parts: [String] = []
        if isActive {
            parts.append("Connected")
        } else if saved != nil {
            // What it takes to join no longer matters.
            parts.append("Saved")
        } else {
            switch security {
            case .open: parts.append("Open")
            case .password, .sae: parts.append("Secured")
            case .other: parts.append("Can't be joined from here")
            }
        }
        parts.append("\(signalTitle) signal")
        return parts.joined(separator: " · ")
    }

    /// What it takes to join an access point, from its `Flags`, `WpaFlags`
    /// and `RsnFlags`.
    public static func security(flags: UInt32, wpa: UInt32, rsn: UInt32) -> Security {
        let keys = wpa | rsn
        // Key management: 0x100 is a shared password, 0x200 is 802.1X,
        // and 0x400 is SAE.
        if keys & 0x200 != 0 {
            return .other
        }
        if keys & 0x100 != 0 {
            return .password
        }
        if keys & 0x400 != 0 {
            return .sae
        }
        if keys != 0 {
            return .other
        }
        // Privacy with no WPA is WEP.
        return flags & 0x1 != 0 ? .other : .open
    }
}

/// The computer's Wi-Fi: whether it has any, whether it's on, and the
/// networks in range.
public struct WiFiState: Hashable, Sendable {

    /// Whether NetworkManager answered.
    public var hasService = false

    /// Whether the computer has a Wi-Fi device.
    public var hasDevice = false

    /// Whether Wi-Fi is on. A switch on the computer can hold it off.
    public var isEnabled = false

    /// The network the computer is on first, then the rest by signal.
    public var networks: [WiFiNetwork] = []

    public init() { }

    /// Why there's nothing to show, when there isn't.
    public var note: String? {
        if !hasService {
            return "NetworkManager isn't running, so there's no Wi-Fi to show."
        }
        if !hasDevice {
            return "This computer has no Wi-Fi."
        }
        return nil
    }

    /// An access point as it's read.
    public struct AccessPoint: Hashable, Sendable {

        public var path: String

        public var device: String

        public var ssid: String

        public var strength: UInt8

        public var flags: UInt32

        public var wpaFlags: UInt32

        public var rsnFlags: UInt32

        public var isActive: Bool

        public init(
            path: String,
            device: String,
            ssid: String,
            strength: UInt8,
            flags: UInt32 = 0,
            wpaFlags: UInt32 = 0,
            rsnFlags: UInt32 = 0,
            isActive: Bool = false
        ) {
            self.path = path
            self.device = device
            self.ssid = ssid
            self.strength = strength
            self.flags = flags
            self.wpaFlags = wpaFlags
            self.rsnFlags = rsnFlags
            self.isActive = isActive
        }
    }

    /// The networks access points make: one for each name, with its
    /// strongest access point, and no network for one that hides its name.
    ///
    /// - Parameter saved: The saved connections' paths, by their networks'
    ///   names.
    public static func networks(from accessPoints: [AccessPoint], saved: [String: String]) -> [WiFiNetwork] {
        var networks: [String: WiFiNetwork] = [:]
        for accessPoint in accessPoints where !accessPoint.ssid.isEmpty {
            var network = WiFiNetwork(
                ssid: accessPoint.ssid,
                strength: min(accessPoint.strength, 100),
                security: WiFiNetwork.security(flags: accessPoint.flags, wpa: accessPoint.wpaFlags, rsn: accessPoint.rsnFlags),
                isActive: accessPoint.isActive,
                accessPoint: accessPoint.path,
                device: accessPoint.device,
                saved: saved[accessPoint.ssid]
            )
            if let other = networks[network.ssid] {
                // The access point the computer is on, or else the
                // strongest, stands for the network.
                if other.isActive || (!network.isActive && other.strength >= network.strength) {
                    network = other
                }
            }
            networks[network.ssid] = network
        }
        return networks.values.sorted {
            if $0.isActive != $1.isActive {
                return $0.isActive
            }
            if $0.strength != $1.strength {
                return $0.strength > $1.strength
            }
            return $0.ssid < $1.ssid
        }
    }
}
