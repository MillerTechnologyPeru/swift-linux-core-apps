//
//  NetworkClient.swift
//  CoreApps
//

import Foundation
#if canImport(DBus)
import DBus
#endif

/// The computer's connections through NetworkManager, on the system bus:
/// its network ports, its VPNs, its hotspot, and what's saved for each.
public final class NetworkClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the system bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> NetworkClient {
        NetworkClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    /// Something each time NetworkManager says anything changed.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            SystemBusConnection.under(SystemBus.networkPath),
            .nameOwnerChanged(name: SystemBus.networkName),
        ])
    }

    // MARK: Reading

    private static let activeInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.Connection.Active")!

    private static func device(_ kind: String) -> DBusInterface {
        DBusInterface(rawValue: "org.freedesktop.NetworkManager.Device." + kind)!
    }

    private func properties(_ path: DBusObjectPath, _ interface: DBusInterface) async -> [String: DBusMessageArgument]? {
        try? await connection.getAllProperties(destination: SystemBus.networkName, path: path, interface: interface)
    }

    private struct Active {
        var path: DBusObjectPath
        var saved: String?
        var state: UInt32
        var devices: [DBusObjectPath]
        var properties: [String: DBusMessageArgument]
    }

    private func actives(_ manager: [String: DBusMessageArgument]) async -> [Active] {
        var actives: [Active] = []
        for path in SystemBusConnection.paths(manager["ActiveConnections"]) {
            guard let properties = await properties(path, Self.activeInterface) else { continue }
            var active = Active(path: path, state: 0, devices: SystemBusConnection.paths(properties["Devices"]), properties: properties)
            if case let .objectPath(saved)? = properties["Connection"] { active.saved = saved.rawValue }
            if case let .uint32(state)? = properties["State"] { active.state = state }
            actives.append(active)
        }
        return actives
    }

    public func read() async -> NetworkState {
        var state = NetworkState()
        guard let manager = await properties(SystemBus.networkPath, SystemBus.networkInterface) else { return state }
        state.hasService = true
        let actives = await actives(manager)

        for path in SystemBusConnection.paths(manager["Devices"]) {
            guard let device = await properties(path, SystemBus.networkDeviceInterface),
                  device["Managed"] != .boolean(false), case let .uint32(type)? = device["DeviceType"]
            else { continue }
            let active = actives.first { $0.devices.contains(path) }
            if type == 1 {
                guard case let .uint32(number)? = device["State"] else { continue }
                var wired = WiredDevice(
                    id: path.rawValue, interface: device["Interface"]?.stringValue ?? "",
                    status: WiredDevice.status(number), saved: active?.saved
                )
                if case let .uint32(speed)? = await properties(path, Self.device("Wired"))?["Speed"], speed > 0 { wired.speed = speed }
                state.wired.append(wired)
            } else if type == 2 {
                state.wifiDevice = state.wifiDevice ?? path.rawValue
                // 0x40 is being an access point.
                if state.hotspot == nil, let wireless = await properties(path, SystemBus.networkWirelessInterface),
                   case let .uint32(abilities)? = wireless["WirelessCapabilities"], abilities & 0x40 != 0 {
                    state.hotspot = Hotspot(device: path.rawValue)
                }
            }
        }
        state.wired.sort { $0.interface < $1.interface }

        for (path, settings) in await saved() {
            let active = actives.first { $0.saved == path.rawValue }
            let status: VPNConnection.Status = active?.state == 2 ? .connected : active?.state == 1 ? .connecting : .off
            switch settings.type {
            case "vpn":
                let data = Self.strings(settings["vpn", "data"])
                state.vpns.append(VPNConnection(
                    id: path.rawValue, name: settings.id, kind: VPNConnection.kind(service: settings["vpn", "service-type"]?.stringValue ?? ""),
                    status: status, active: active?.path.rawValue,
                    // OpenVPN's kinds are `tls`, `password`, `password-tls`
                    // and `static-key`.
                    hasAccount: data["connection-type"].map { $0.contains("password") } ?? true
                ))
            case "wireguard":
                state.vpns.append(VPNConnection(
                    id: path.rawValue, name: settings.id, kind: "WireGuard", status: status, active: active?.path.rawValue
                ))
            case "802-11-wireless" where settings["802-11-wireless", "mode"]?.stringValue == "ap":
                guard state.hotspot != nil, state.hotspot?.isOn != true else { continue }
                state.hotspot?.saved = path.rawValue
                state.hotspot?.name = WiFiClient.ssid(settings["802-11-wireless", "ssid"]) ?? ""
                state.hotspot?.active = active?.path.rawValue
                state.hotspot?.isOn = active != nil
            default:
                break
            }
        }
        state.vpns.sort { ($0.name, $0.id) < ($1.name, $1.id) }
        return state
    }

    private func saved() async -> [(DBusObjectPath, NetworkSettings)] {
        guard let reply = try? await connection.callMethod(
            destination: SystemBus.networkName, path: SystemBus.networkSettingsPath, interface: SystemBus.networkSettingsInterface,
            method: DBusMember(rawValue: "ListConnections")!
        ) else { return [] }
        var saved: [(DBusObjectPath, NetworkSettings)] = []
        for path in SystemBusConnection.paths(reply.first) {
            if let settings = try? await settings(of: path.rawValue) { saved.append((path, settings)) }
        }
        return saved
    }

    /// An `a{ss}`.
    private static func strings(_ argument: DBusMessageArgument?) -> [String: String] {
        guard case let .dictionary(dictionary)? = argument else { return [:] }
        return NetworkSettings.values(dictionary).compactMapValues(\.stringValue)
    }

    private static func argument(_ strings: [String: String]) -> DBusMessageArgument {
        let entries = strings.sorted { $0.key < $1.key }.map {
            DBusMessageArgument.Dictionary.Entry(key: .string($0.key), value: .string($0.value))
        }
        return .dictionary(.init(keyType: .string, valueType: .string, entries)!)
    }

    private func settings(of saved: String) async throws -> NetworkSettings {
        guard let path = DBusObjectPath(rawValue: saved) else { throw SystemChangeFailure.unavailable }
        let reply = try await connection.callMethod(
            destination: SystemBus.networkName, path: path, interface: SystemBus.networkSavedInterface,
            method: DBusMember(rawValue: "GetSettings")!
        )
        guard let settings = NetworkSettings(reply.first) else { throw SystemChangeFailure.unavailable }
        return settings
    }

    /// What the user chose for a saved connection.
    public func options(of saved: String) async -> ConnectionOptions? {
        try? await settings(of: saved).options
    }

    /// What a saved connection has while it's up, or `nil` when it isn't.
    public func details(of saved: String) async -> ConnectionDetails? {
        guard let manager = await properties(SystemBus.networkPath, SystemBus.networkInterface),
              let active = await actives(manager).first(where: { $0.saved == saved && $0.state == 2 })
        else { return nil }
        var details = ConnectionDetails()
        for kind in ["Ip4", "Ip6"] {
            guard case let .objectPath(path)? = active.properties[kind + "Config"], path.rawValue != "/",
                  let values = await properties(path, DBusInterface(rawValue: "org.freedesktop.NetworkManager.\(kind.uppercased())Config")!)
            else { continue }
            details.addresses += NetworkSettings.addresses(values["AddressData"]).map { "\($0.address)" }
            if let gateway = values["Gateway"]?.stringValue, !gateway.isEmpty { details.gateways.append(gateway) }
            if case let .array(servers)? = values["NameserverData"] {
                for case let .dictionary(server) in servers {
                    if let address = NetworkSettings.values(server)["address"]?.stringValue { details.servers.append(address) }
                }
            } else if case let .array(servers)? = values["Nameservers"] {
                for case let .array(server) in servers {
                    let bytes = server.compactMap { element -> UInt8? in
                        guard case let .byte(byte) = element else { return nil }
                        return byte
                    }
                    if let address = IPAddress(bytes: bytes) { details.servers.append("\(address)") }
                }
            }
        }
        guard let device = active.devices.first else { return details }
        if let address = await properties(device, SystemBus.networkDeviceInterface)?["HwAddress"]?.stringValue, !address.isEmpty {
            details.hardwareAddress = address
        }
        if case let .uint32(speed)? = await properties(device, Self.device("Wired"))?["Speed"], speed > 0 {
            details.speed = speed
        }
        if let wireless = await properties(device, SystemBus.networkWirelessInterface) {
            // In kilobits.
            if case let .uint32(rate)? = wireless["Bitrate"], rate >= 1000 { details.speed = rate / 1000 }
            if case let .objectPath(point)? = wireless["ActiveAccessPoint"], point.rawValue != "/",
               case let .uint32(frequency)? = await properties(point, SystemBus.networkAccessPointInterface)?["Frequency"] {
                details.frequency = frequency
            }
        }
        return details
    }

    /// A saved Wi-Fi network's password, which the user may be asked to
    /// prove they can see; `nil` for a network without one.
    public func password(of saved: String) async throws -> String? {
        guard let path = DBusObjectPath(rawValue: saved) else { throw SystemChangeFailure.unavailable }
        let group = "802-11-wireless-security"
        guard try await settings(of: saved).groups[group] != nil else { return nil }
        let reply = try await connection.callAsking(
            destination: SystemBus.networkName, path: path, interface: SystemBus.networkSavedInterface,
            method: "GetSecrets", arguments: [.string(group)]
        )
        return NetworkSettings(reply.first)?[group, "psk"]?.stringValue
    }

    // MARK: Changing

    /// Changes what's saved for a connection, and has it go by that at once
    /// if it's up.
    public func setOptions(_ options: ConnectionOptions, of saved: String) async throws {
        var settings = try await settings(of: saved)
        settings.options = options
        try await update(saved, settings)
        guard let manager = await properties(SystemBus.networkPath, SystemBus.networkInterface),
              let active = await actives(manager).first(where: { $0.saved == saved }), let device = active.devices.first
        else { return }
        // What can't be changed while it's up is as it's next joined.
        _ = try? await connection.callMethod(
            destination: SystemBus.networkName, path: device, interface: SystemBus.networkDeviceInterface,
            method: DBusMember(rawValue: "Reapply")!, arguments: [NetworkSettings().argument, .uint64(0), .uint32(0)]
        )
    }

    /// NetworkManager keeps the passwords it has when there are none in
    /// the settings it's given.
    private func update(_ saved: String, _ settings: NetworkSettings) async throws {
        guard let path = DBusObjectPath(rawValue: saved) else { throw SystemChangeFailure.unavailable }
        try await connection.callAsking(
            destination: SystemBus.networkName, path: path, interface: SystemBus.networkSavedInterface,
            method: "Update", arguments: [settings.argument]
        )
    }

    public func forget(_ saved: String) async throws {
        guard let path = DBusObjectPath(rawValue: saved) else { return }
        try await connection.callAsking(
            destination: SystemBus.networkName, path: path, interface: SystemBus.networkSavedInterface, method: "Delete"
        )
    }

    func add(_ settings: NetworkSettings) async throws -> String {
        var settings = settings
        settings["connection", "uuid"] = .string(UUID().uuidString.lowercased())
        let reply = try await connection.callAsking(
            destination: SystemBus.networkName, path: SystemBus.networkSettingsPath, interface: SystemBus.networkSettingsInterface,
            method: "AddConnection", arguments: [settings.argument]
        )
        guard case let .objectPath(path)? = reply.first else { throw SystemChangeFailure.unavailable }
        return path.rawValue
    }

    /// Brings a saved connection up, and returns once it is.
    private func activate(_ saved: String, on device: String = "/") async throws {
        guard let path = DBusObjectPath(rawValue: saved), let device = DBusObjectPath(rawValue: device) else { return }
        let reply = try await connection.callAsking(
            destination: SystemBus.networkName, path: SystemBus.networkPath, interface: SystemBus.networkInterface,
            method: "ActivateConnection",
            arguments: [.objectPath(path), .objectPath(device), .objectPath(DBusObjectPath(rawValue: "/")!)]
        )
        if case let .objectPath(active)? = reply.first, await !connection.networkActivates(active) {
            throw WiFiFailure.notJoined
        }
    }

    private func deactivate(_ active: String) async throws {
        guard let path = DBusObjectPath(rawValue: active) else { return }
        try await connection.callAsking(
            destination: SystemBus.networkName, path: SystemBus.networkPath, interface: SystemBus.networkInterface,
            method: "DeactivateConnection", arguments: [.objectPath(path)]
        )
    }

    /// Connects or disconnects a network port.
    public func setConnected(_ isConnected: Bool, _ device: WiredDevice) async throws {
        guard isConnected else {
            guard let path = DBusObjectPath(rawValue: device.id) else { return }
            try await connection.callAsking(
                destination: SystemBus.networkName, path: path, interface: SystemBus.networkDeviceInterface, method: "Disconnect"
            )
            return
        }
        // The best of what's saved for it.
        try await activate("/", on: device.id)
    }

    // MARK: VPNs

    public func setConnected(_ isConnected: Bool, _ vpn: VPNConnection) async throws {
        if isConnected {
            try await activate(vpn.id)
        } else if let active = vpn.active {
            try await deactivate(active)
        }
    }

    /// Sets a VPN up from a file: WireGuard's here, and OpenVPN's by
    /// NetworkManager's own tool, whose plugin knows how.
    public func addVPN(from file: URL) async throws {
        let name = file.deletingPathExtension().lastPathComponent
        if file.pathExtension.lowercased() == "ovpn" {
            return try await Self.importOpenVPN(file)
        }
        guard let data = try? Data(contentsOf: file), data.count < 1 << 20 else { throw WireGuardFile.Failure.notOne }
        _ = try await add(Self.settings(WireGuardFile(String(decoding: data, as: UTF8.self)), name: name))
    }

    static func settings(_ file: WireGuardFile, name: String) -> NetworkSettings {
        var settings = NetworkSettings(["connection": [
            "id": .string(name), "type": .string("wireguard"), "autoconnect": .boolean(false),
            "interface-name": .string(WireGuardFile.interfaceName(name)),
        ]])
        let peers = file.peers.map { peer in
            var values: [String: DBusMessageArgument] = [
                "public-key": .string(peer.publicKey),
                "allowed-ips": NetworkSettings.strings(peer.allowed.map(\.description)),
            ]
            values["endpoint"] = peer.endpoint.map(DBusMessageArgument.string)
            values["persistent-keepalive"] = peer.keepalive.map(DBusMessageArgument.uint32)
            if let key = peer.presharedKey {
                values["preshared-key"] = .string(key)
                // Kept by the system, as the private key is.
                values["preshared-key-flags"] = .uint32(0)
            }
            return NetworkSettings.dictionary(values)
        }
        var interface: [String: DBusMessageArgument] = [
            "private-key": .string(file.privateKey),
            "peers": NetworkSettings.array(.dictionary(.init(key: .string, value: .variant)!), peers),
        ]
        interface["listen-port"] = file.port.map(DBusMessageArgument.uint32)
        interface["mtu"] = file.mtu.map(DBusMessageArgument.uint32)
        settings.groups["wireguard"] = interface
        for isIPv6 in [false, true] {
            let addresses = file.addresses.filter { $0.address.isIPv6 == isIPv6 }
            let servers = file.servers.filter { $0.isIPv6 == isIPv6 }
            settings.setIP(IPSettings(method: addresses.isEmpty ? .off : .manual, addresses: addresses, servers: servers), isIPv6: isIPv6)
            if !addresses.isEmpty, !servers.isEmpty {
                // Every name is looked up there unless the file says which,
                // as with wg-quick.
                settings[isIPv6 ? "ipv6" : "ipv4", "dns-search"] = NetworkSettings.strings(file.domains.isEmpty ? ["~"] : file.domains)
            }
        }
        return settings
    }

    private static func importOpenVPN(_ file: URL) async throws {
        let problem: String? = await Task.detached {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/nmcli")
            process.arguments = ["connection", "import", "type", "openvpn", "file", file.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = output
            do {
                try process.run()
            } catch {
                return "This system can't read OpenVPN's files."
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus != 0 else { return nil }
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.contains("plugin") ? "This system doesn't have NetworkManager's plugin for OpenVPN." : text
        }.value
        if let problem { throw SystemChangeFailure.refused(problem) }
    }

    /// The name a VPN is logged in to with.
    public func accountName(of vpn: VPNConnection) async -> String {
        guard let settings = try? await settings(of: vpn.id) else { return "" }
        return Self.strings(settings["vpn", "data"])["username"] ?? settings["vpn", "user-name"]?.stringValue ?? ""
    }

    /// Sets the name and the password a VPN is logged in to with, which
    /// the system keeps.
    public func setAccount(name: String, password: String, of vpn: VPNConnection) async throws {
        var settings = try await settings(of: vpn.id)
        var data = Self.strings(settings["vpn", "data"])
        data["username"] = name
        data["password-flags"] = "0"
        settings["vpn", "data"] = Self.argument(data)
        settings["vpn", "secrets"] = Self.argument(["password": password])
        try await update(vpn.id, settings)
    }

    // MARK: Wi-Fi

    /// Joins a network that doesn't say its name.
    public func joinHidden(name: String, security: WiFiNetwork.Security, password: String?, device: String) async throws {
        let saved = try await add(Self.hiddenNetwork(name: name, security: security, password: password))
        do {
            try await activate(saved, on: device)
        } catch {
            // It's typed again, not kept wrong.
            try? await forget(saved)
            throw error
        }
    }

    static func hiddenNetwork(name: String, security: WiFiNetwork.Security, password: String?) -> NetworkSettings {
        var settings = NetworkSettings([
            "connection": ["id": .string(name), "type": .string("802-11-wireless")],
            "802-11-wireless": ["ssid": NetworkSettings.bytes(name.utf8), "hidden": .boolean(true)],
        ])
        if security != .open, let password {
            settings.groups["802-11-wireless-security"] = [
                "key-mgmt": .string(security == .sae ? "sae" : "wpa-psk"), "psk": .string(password),
            ]
        }
        return settings
    }

    /// Turns the hotspot on, with a name and a password that are kept.
    public func startHotspot(_ hotspot: Hotspot, name: String, password: String) async throws {
        let saved: String
        if let old = hotspot.saved {
            var settings = try await settings(of: old)
            settings["802-11-wireless", "ssid"] = NetworkSettings.bytes(name.utf8)
            settings["802-11-wireless-security", "psk"] = .string(password)
            try await update(old, settings)
            saved = old
        } else {
            saved = try await add(Self.hotspot(name: name, password: password))
        }
        try await activate(saved, on: hotspot.device)
    }

    static func hotspot(name: String, password: String) -> NetworkSettings {
        NetworkSettings([
            "connection": ["id": .string("Hotspot"), "type": .string("802-11-wireless"), "autoconnect": .boolean(false)],
            "802-11-wireless": ["ssid": NetworkSettings.bytes(name.utf8), "mode": .string("ap")],
            "802-11-wireless-security": [
                "key-mgmt": .string("wpa-psk"), "psk": .string(password),
                // WPA 2 alone, which everything made since 2006 has.
                "proto": NetworkSettings.strings(["rsn"]), "pairwise": NetworkSettings.strings(["ccmp"]),
                "group": NetworkSettings.strings(["ccmp"]),
            ],
            // The computer gives out addresses and passes everything on.
            "ipv4": ["method": .string("shared")],
            "ipv6": ["method": .string("ignore")],
        ])
    }

    public func stopHotspot(_ hotspot: Hotspot) async throws {
        if let active = hotspot.active { try await deactivate(active) }
    }

    #else

    /// This platform has no D-Bus, so there's no NetworkManager to ask.
    public static func connect(address: String? = nil) async throws -> NetworkClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func read() async -> NetworkState { NetworkState() }

    public func options(of saved: String) async -> ConnectionOptions? { nil }

    public func details(of saved: String) async -> ConnectionDetails? { nil }

    public func password(of saved: String) async throws -> String? { throw SystemChangeFailure.unavailable }

    public func setOptions(_ options: ConnectionOptions, of saved: String) async throws { throw SystemChangeFailure.unavailable }

    public func forget(_ saved: String) async throws { throw SystemChangeFailure.unavailable }

    public func setConnected(_ isConnected: Bool, _ device: WiredDevice) async throws { throw SystemChangeFailure.unavailable }

    public func setConnected(_ isConnected: Bool, _ vpn: VPNConnection) async throws { throw SystemChangeFailure.unavailable }

    public func addVPN(from file: URL) async throws { throw SystemChangeFailure.unavailable }

    public func accountName(of vpn: VPNConnection) async -> String { "" }

    public func setAccount(name: String, password: String, of vpn: VPNConnection) async throws { throw SystemChangeFailure.unavailable }

    public func joinHidden(name: String, security: WiFiNetwork.Security, password: String?, device: String) async throws {
        throw SystemChangeFailure.unavailable
    }

    public func startHotspot(_ hotspot: Hotspot, name: String, password: String) async throws { throw SystemChangeFailure.unavailable }

    public func stopHotspot(_ hotspot: Hotspot) async throws { throw SystemChangeFailure.unavailable }

    #endif
}
