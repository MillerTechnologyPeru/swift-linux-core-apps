//
//  WiFiClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// Why a network wasn't joined.
public enum WiFiFailure: Error, Hashable, Sendable {

    /// NetworkManager tried and gave up: most often a wrong password, or
    /// a network that went out of range.
    case notJoined
}

/// The computer's Wi-Fi through NetworkManager, on the system bus: read,
/// followed, switched, and its networks joined and forgotten.
///
/// ```swift
/// let client = try await WiFiClient.connect()
/// let state = await client.read()
/// try await client.join(state.networks[0], password: "…")
/// ```
public final class WiFiClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the system bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> WiFiClient {
        WiFiClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    // MARK: Reading

    /// Wi-Fi as it is now. Without NetworkManager, or a Wi-Fi device, there
    /// is none.
    public func read() async -> WiFiState {
        var state = WiFiState()
        guard (try? await connection.nameHasOwner(SystemBus.networkName)) == true,
              let manager = try? await connection.getAllProperties(
                  destination: SystemBus.networkName,
                  path: SystemBus.networkPath,
                  interface: SystemBus.networkInterface
              )
        else {
            return state
        }
        state.hasService = true
        if case let .boolean(enabled)? = manager["WirelessEnabled"] {
            state.isEnabled = enabled
        }
        if case let .boolean(hardware)? = manager["WirelessHardwareEnabled"], !hardware {
            state.isEnabled = false
        }
        var accessPoints: [WiFiState.AccessPoint] = []
        for device in SystemBusConnection.paths(manager["Devices"]) {
            // 2 is Wi-Fi.
            guard let properties = try? await connection.getAllProperties(
                destination: SystemBus.networkName,
                path: device,
                interface: SystemBus.networkDeviceInterface
            ), case let .uint32(type)? = properties["DeviceType"], type == 2 else { continue }
            state.hasDevice = true
            guard state.isEnabled, let wireless = try? await connection.getAllProperties(
                destination: SystemBus.networkName,
                path: device,
                interface: SystemBus.networkWirelessInterface
            ) else { continue }
            var active: DBusObjectPath?
            if case let .objectPath(path)? = wireless["ActiveAccessPoint"] {
                active = path
            }
            for path in SystemBusConnection.paths(wireless["AccessPoints"]) {
                guard let properties = try? await connection.getAllProperties(
                    destination: SystemBus.networkName,
                    path: path,
                    interface: SystemBus.networkAccessPointInterface
                ) else { continue }
                accessPoints.append(Self.accessPoint(path: path, device: device, properties: properties, isActive: path == active))
            }
        }
        if !accessPoints.isEmpty {
            state.networks = WiFiState.networks(from: accessPoints, saved: await savedConnections())
        }
        return state
    }

    /// Something each time NetworkManager says anything changed: when to
    /// read again.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [SystemBusConnection.under(SystemBus.networkPath)])
    }

    /// The saved Wi-Fi connections' paths, by their networks' names.
    private func savedConnections() async -> [String: String] {
        guard let reply = try? await connection.callMethod(
            destination: SystemBus.networkName,
            path: SystemBus.networkSettingsPath,
            interface: SystemBus.networkSettingsInterface,
            method: DBusMember(rawValue: "ListConnections")!
        ) else { return [:] }
        var saved: [String: String] = [:]
        for path in SystemBusConnection.paths(reply.first) {
            guard let settings = try? await connection.callMethod(
                destination: SystemBus.networkName,
                path: path,
                interface: SystemBus.networkSavedInterface,
                method: DBusMember(rawValue: "GetSettings")!
            ), let ssid = Self.savedSSID(settings.first), !ssid.isEmpty else { continue }
            saved[ssid] = saved[ssid] ?? path.rawValue
        }
        return saved
    }

    // MARK: Changing

    /// Turns Wi-Fi on or off.
    public func setEnabled(_ isEnabled: Bool) async throws {
        try await connection.setProperty(
            destination: SystemBus.networkName,
            path: SystemBus.networkPath,
            interface: SystemBus.networkInterface,
            name: "WirelessEnabled",
            value: .boolean(isEnabled)
        )
    }

    /// Has every Wi-Fi device look for networks again. NetworkManager
    /// refuses when it has only just looked, which is fine.
    public func scan() async {
        guard let manager = try? await connection.getAllProperties(
            destination: SystemBus.networkName,
            path: SystemBus.networkPath,
            interface: SystemBus.networkInterface
        ), let options = DBusMessageArgument.Dictionary(keyType: .string, valueType: .variant, []) else { return }
        for device in SystemBusConnection.paths(manager["Devices"]) {
            _ = try? await connection.callMethod(
                destination: SystemBus.networkName,
                path: device,
                interface: SystemBus.networkWirelessInterface,
                method: DBusMember(rawValue: "RequestScan")!,
                arguments: [.dictionary(options)]
            )
        }
    }

    /// Joins a network: with its saved connection, or a new one that
    /// NetworkManager fills in from the access point and saves.
    ///
    /// Returns once the computer is on the network. NetworkManager takes a
    /// connection before it tries it, so a wrong password shows only as
    /// the try failing: the connection made for it is deleted then, for
    /// the password to be asked again.
    ///
    /// - Parameter password: For a network that needs one that isn't saved.
    /// - Throws: `WiFiFailure.notJoined` when the try fails, or
    ///   NetworkManager's error when it won't try.
    public func join(_ network: WiFiNetwork, password: String? = nil) async throws {
        guard let device = DBusObjectPath(rawValue: network.device),
              let accessPoint = DBusObjectPath(rawValue: network.accessPoint)
        else {
            throw DBusProtocolError.invalidValue("The network has no access point")
        }
        if let saved = network.saved.flatMap(DBusObjectPath.init(rawValue:)) {
            let reply = try await connection.callMethod(
                destination: SystemBus.networkName,
                path: SystemBus.networkPath,
                interface: SystemBus.networkInterface,
                method: DBusMember(rawValue: "ActivateConnection")!,
                arguments: [.objectPath(saved), .objectPath(device), .objectPath(accessPoint)]
            )
            if case let .objectPath(active)? = reply.first, await !connection.networkActivates(active) {
                throw WiFiFailure.notJoined
            }
            return
        }
        let reply = try await connection.callMethod(
            destination: SystemBus.networkName,
            path: SystemBus.networkPath,
            interface: SystemBus.networkInterface,
            method: DBusMember(rawValue: "AddAndActivateConnection")!,
            arguments: [
                try Self.newConnection(for: network, password: password),
                .objectPath(device),
                .objectPath(accessPoint),
            ]
        )
        // The connection it saved, and the try.
        guard reply.count == 2, case let .objectPath(saved) = reply[0], case let .objectPath(active) = reply[1] else {
            return
        }
        if await !connection.networkActivates(active) {
            _ = try? await connection.callMethod(
                destination: SystemBus.networkName,
                path: saved,
                interface: SystemBus.networkSavedInterface,
                method: DBusMember(rawValue: "Delete")!
            )
            throw WiFiFailure.notJoined
        }
    }

    /// Leaves the network a device is on. NetworkManager won't join it
    /// again by itself until it's joined by hand.
    public func leave(_ network: WiFiNetwork) async throws {
        guard let device = DBusObjectPath(rawValue: network.device) else { return }
        try await connection.callMethod(
            destination: SystemBus.networkName,
            path: device,
            interface: SystemBus.networkDeviceInterface,
            method: DBusMember(rawValue: "Disconnect")!
        )
    }

    /// Forgets a network: deletes the connection saved for it, with its
    /// password, which also leaves it.
    public func forget(_ network: WiFiNetwork) async throws {
        guard let saved = network.saved.flatMap(DBusObjectPath.init(rawValue:)) else { return }
        try await connection.callMethod(
            destination: SystemBus.networkName,
            path: saved,
            interface: SystemBus.networkSavedInterface,
            method: DBusMember(rawValue: "Delete")!
        )
    }

    // MARK: Arguments

    /// An access point from its properties.
    static func accessPoint(
        path: DBusObjectPath,
        device: DBusObjectPath,
        properties: [String: DBusMessageArgument],
        isActive: Bool
    ) -> WiFiState.AccessPoint {
        func number(_ key: String) -> UInt32 {
            if case let .uint32(value)? = properties[key] { return value }
            return 0
        }
        var strength: UInt8 = 0
        if case let .byte(value)? = properties["Strength"] {
            strength = value
        }
        return WiFiState.AccessPoint(
            path: path.rawValue,
            device: device.rawValue,
            ssid: ssid(properties["Ssid"]) ?? "",
            strength: strength,
            flags: number("Flags"),
            wpaFlags: number("WpaFlags"),
            rsnFlags: number("RsnFlags"),
            isActive: isActive
        )
    }

    /// A network's name from the bytes NetworkManager gives.
    static func ssid(_ argument: DBusMessageArgument?) -> String? {
        guard case let .array(bytes)? = argument else { return nil }
        return String(decoding: bytes.compactMap { element -> UInt8? in
            guard case let .byte(byte) = element else { return nil }
            return byte
        }, as: UTF8.self)
    }

    /// The network a saved connection is for, from its settings,
    /// `a{sa{sv}}`; nil for one that isn't Wi-Fi.
    static func savedSSID(_ settings: DBusMessageArgument?) -> String? {
        guard case let .dictionary(groups)? = settings else { return nil }
        for group in groups where group.key.stringValue == "802-11-wireless" {
            guard case let .dictionary(values) = group.value else { continue }
            // The computer's own hotspot isn't one to join.
            if NetworkSettings.values(values)["mode"]?.stringValue == "ap" { return nil }
            for value in values where value.key.stringValue == "ssid" {
                var bytes = value.value
                if case let .variant(variant) = bytes {
                    bytes = variant.element
                }
                return ssid(bytes)
            }
        }
        return nil
    }

    /// What a new connection says of itself, `a{sa{sv}}`: only the
    /// password and its kind, since NetworkManager has the rest from the
    /// access point.
    static func newConnection(for network: WiFiNetwork, password: String?) throws -> DBusMessageArgument {
        guard let groupType = DBusSignature.DictionaryType(key: .string, value: .variant) else {
            throw DBusProtocolError.invalidValue("Could not make the a{sv} type")
        }
        var groups: [DBusMessageArgument.Dictionary.Entry] = []
        if let password, network.security == .password || network.security == .sae {
            let security = [
                DBusMessageArgument.Dictionary.Entry(
                    key: .string("key-mgmt"),
                    value: .variant(.init(.string(network.security == .sae ? "sae" : "wpa-psk")))
                ),
                DBusMessageArgument.Dictionary.Entry(key: .string("psk"), value: .variant(.init(.string(password)))),
            ]
            guard let group = DBusMessageArgument.Dictionary(keyType: .string, valueType: .variant, security) else {
                throw DBusProtocolError.invalidValue("Could not build the network's security")
            }
            groups.append(.init(key: .string("802-11-wireless-security"), value: .dictionary(group)))
        }
        guard let settings = DBusMessageArgument.Dictionary(keyType: .string, valueType: .dictionary(groupType), groups) else {
            throw DBusProtocolError.invalidValue("Could not build the connection")
        }
        return .dictionary(settings)
    }

    #else

    /// This platform has no D-Bus, so there's no NetworkManager to ask.
    public static func connect(address: String? = nil) async throws -> WiFiClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> WiFiState {
        WiFiState()
    }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func setEnabled(_ isEnabled: Bool) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func scan() async { }

    public func join(_ network: WiFiNetwork, password: String? = nil) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func leave(_ network: WiFiNetwork) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func forget(_ network: WiFiNetwork) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    #endif
}

#if canImport(DBus)

extension DBusConnection {

    /// Waits for an active connection to be up, and says whether it got
    /// there. One whose state can't be read at all is taken to be up, as
    /// there's nothing to say it isn't.
    func networkActivates(_ active: DBusObjectPath, within limit: Duration = .seconds(45)) async -> Bool {
        let interface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.Connection.Active")!
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        var wasRead = false
        while clock.now < deadline {
            let state = try? await getProperty(
                destination: SystemBus.networkName,
                path: active,
                interface: interface,
                name: "State"
            )
            guard case let .uint32(state)? = state else {
                // Gone: NetworkManager removes a try that failed.
                return !wasRead
            }
            wasRead = true
            switch state {
            case 2:
                return true
            case 3, 4:
                return false
            default:
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        return false
    }
}

#endif
