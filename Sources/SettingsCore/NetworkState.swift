//
//  NetworkState.swift
//  CoreApps
//

/// A network port with a cable, or room for one.
public struct WiredDevice: Identifiable, Hashable, Sendable {

    /// The device's object path.
    public var id: String

    /// What the system calls it: `eth0`.
    public var interface: String

    public var status: Status

    /// The object path of the connection it's on.
    public var saved: String?

    /// In megabits a second.
    public var speed: UInt32?

    public enum Status: Hashable, Sendable {
        case unplugged
        case off
        case connecting
        case connected
    }

    public init(id: String, interface: String, status: Status, saved: String? = nil, speed: UInt32? = nil) {
        self.id = id
        self.interface = interface
        self.status = status
        self.saved = saved
        self.speed = speed
    }

    public var detail: String {
        switch status {
        case .unplugged: return "No cable"
        case .off: return "Not connected"
        case .connecting: return "Connecting…"
        case .connected:
            var details = ConnectionDetails()
            details.speed = speed
            return "Connected" + (details.speedTitle.map { " · " + $0 } ?? "")
        }
    }

    /// From NetworkManager's number for a device's state.
    static func status(_ state: UInt32) -> Status {
        switch state {
        case 100: .connected
        case 40..<100: .connecting
        case 20: .unplugged
        default: .off
        }
    }
}

/// A VPN that's been set up.
public struct VPNConnection: Identifiable, Hashable, Sendable {

    /// Its saved connection's object path.
    public var id: String

    public var name: String

    /// `WireGuard`, `OpenVPN`.
    public var kind: String

    public var status: Status

    /// The object path of the connection as it's up.
    public var active: String?

    /// Whether it's logged in to with a name and a password.
    public var hasAccount: Bool

    public enum Status: Hashable, Sendable {
        case off
        case connecting
        case connected
    }

    public init(id: String, name: String, kind: String, status: Status = .off, active: String? = nil, hasAccount: Bool = false) {
        self.id = id
        self.name = name
        self.kind = kind
        self.status = status
        self.active = active
        self.hasAccount = hasAccount
    }

    public var detail: String {
        switch status {
        case .off: kind
        case .connecting: kind + " · Connecting…"
        case .connected: kind + " · Connected"
        }
    }

    /// A kind's name from NetworkManager's for what runs it:
    /// `org.freedesktop.NetworkManager.openvpn`.
    static func kind(service: String) -> String {
        let name = service.split(separator: ".").last.map(String.init) ?? ""
        return [
            "openvpn": "OpenVPN", "vpnc": "Cisco", "openconnect": "AnyConnect", "pptp": "PPTP", "l2tp": "L2TP",
            "strongswan": "IPsec", "libreswan": "IPsec", "fortisslvpn": "Fortinet", "sstp": "SSTP",
        ][name] ?? (name.isEmpty ? "VPN" : name)
    }
}

/// The computer's own Wi-Fi network, for others to use its connection.
public struct Hotspot: Hashable, Sendable {

    /// The Wi-Fi device that can be one.
    public var device: String

    public var isOn: Bool

    /// The connection as it's up, and as it's saved.
    public var active: String?

    public var saved: String?

    public var name: String

    public init(device: String, isOn: Bool = false, active: String? = nil, saved: String? = nil, name: String = "") {
        self.device = device
        self.isOn = isOn
        self.active = active
        self.saved = saved
        self.name = name
    }

    /// Why a name and a password won't do, or `nil` when they will.
    public static func problem(name: String, password: String) -> String? {
        if name.isEmpty { return "The hotspot needs a name." }
        if name.utf8.count > 32 { return "The name is too long for a Wi-Fi network." }
        return problem(password: password)
    }

    public static func problem(password: String) -> String? {
        let characters = password.unicodeScalars
        if characters.count < 8 { return "A Wi-Fi password has at least 8 characters." }
        if characters.count > 63 || !characters.allSatisfy({ (32..<127).contains($0.value) }) {
            return "A Wi-Fi password has at most 63 letters, digits and signs."
        }
        return nil
    }

    /// A password that's easy to type on a phone: no letters that look like
    /// others.
    public static func newPassword() -> String {
        String((0..<12).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
    }
}

/// The computer's connections that aren't a Wi-Fi network to join.
public struct NetworkState: Hashable, Sendable {

    public var hasService = false

    public var wired: [WiredDevice] = []

    public var vpns: [VPNConnection] = []

    /// `nil` when no Wi-Fi device can be one.
    public var hotspot: Hotspot?

    /// The Wi-Fi device, to join a network that doesn't say its name with.
    public var wifiDevice: String?

    public init() { }
}
