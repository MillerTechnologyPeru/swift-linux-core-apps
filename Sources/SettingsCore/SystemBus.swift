//
//  SystemBus.swift
//  CoreApps
//

#if canImport(DBus)

import DBus

/// Where the system's services are on the system bus: NetworkManager for
/// Wi-Fi and the network, BlueZ for Bluetooth, power-profiles-daemon and UPower for
/// power, and hostname1 for the computer's name. The panes for them ask these directly, as the shell's menu bar
/// does.
public enum SystemBus {

    // MARK: NetworkManager

    public static let networkName = DBusBusName(rawValue: "org.freedesktop.NetworkManager")!

    public static let networkPath = DBusObjectPath(rawValue: "/org/freedesktop/NetworkManager")!

    public static let networkInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager")!

    public static let networkDeviceInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.Device")!

    public static let networkWirelessInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.Device.Wireless")!

    public static let networkAccessPointInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.AccessPoint")!

    public static let networkSettingsPath = DBusObjectPath(rawValue: "/org/freedesktop/NetworkManager/Settings")!

    public static let networkSettingsInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.Settings")!

    public static let networkSavedInterface = DBusInterface(rawValue: "org.freedesktop.NetworkManager.Settings.Connection")!

    // MARK: BlueZ

    public static let bluetoothName = DBusBusName(rawValue: "org.bluez")!

    /// Where BlueZ's object manager lists its adapters and devices.
    public static let bluetoothRootPath = DBusObjectPath(rawValue: "/")!

    /// Where its adapters and devices are, and its agent manager.
    public static let bluetoothPath = DBusObjectPath(rawValue: "/org/bluez")!

    public static let objectManagerInterface = DBusInterface(rawValue: "org.freedesktop.DBus.ObjectManager")!

    public static let bluetoothAdapterInterface = DBusInterface(rawValue: "org.bluez.Adapter1")!

    public static let bluetoothDeviceInterface = DBusInterface(rawValue: "org.bluez.Device1")!

    public static let bluetoothBatteryInterface = DBusInterface(rawValue: "org.bluez.Battery1")!

    public static let bluetoothAgentManagerInterface = DBusInterface(rawValue: "org.bluez.AgentManager1")!

    public static let bluetoothAgentInterface = DBusInterface(rawValue: "org.bluez.Agent1")!

    /// Where Settings serves its pairing agent.
    public static let bluetoothAgentPath = DBusObjectPath(rawValue: "/org/pureswift/CoreApps/Settings/BluetoothAgent")!

    // MARK: Power

    public static let powerProfilesName = DBusBusName(rawValue: "net.hadess.PowerProfiles")!

    public static let powerProfilesPath = DBusObjectPath(rawValue: "/net/hadess/PowerProfiles")!

    public static let powerProfilesInterface = DBusInterface(rawValue: "net.hadess.PowerProfiles")!

    public static let batteryName = DBusBusName(rawValue: "org.freedesktop.UPower")!

    /// UPower's display device: every battery the computer has, as one.
    public static let batteryPath = DBusObjectPath(rawValue: "/org/freedesktop/UPower/devices/DisplayDevice")!

    /// UPower itself, which lists the batteries.
    public static let powerPath = DBusObjectPath(rawValue: "/org/freedesktop/UPower")!

    public static let powerInterface = DBusInterface(rawValue: "org.freedesktop.UPower")!

    public static let batteryInterface = DBusInterface(rawValue: "org.freedesktop.UPower.Device")!

    // MARK: The session

    public static let loginName = DBusBusName(rawValue: "org.freedesktop.login1")!

    public static let loginPath = DBusObjectPath(rawValue: "/org/freedesktop/login1")!

    public static let loginInterface = DBusInterface(rawValue: "org.freedesktop.login1.Manager")!

    /// The session Settings is in, or the user's that's in front.
    public static let loginSessionPath = DBusObjectPath(rawValue: "/org/freedesktop/login1/session/auto")!

    public static let loginSessionInterface = DBusInterface(rawValue: "org.freedesktop.login1.Session")!

    // MARK: The clock, the locale, accounts and services

    public static let timedateName = DBusBusName(rawValue: "org.freedesktop.timedate1")!

    public static let timedatePath = DBusObjectPath(rawValue: "/org/freedesktop/timedate1")!

    public static let timedateInterface = DBusInterface(rawValue: "org.freedesktop.timedate1")!

    public static let localeName = DBusBusName(rawValue: "org.freedesktop.locale1")!

    public static let localePath = DBusObjectPath(rawValue: "/org/freedesktop/locale1")!

    public static let localeInterface = DBusInterface(rawValue: "org.freedesktop.locale1")!

    public static let accountsName = DBusBusName(rawValue: "org.freedesktop.Accounts")!

    public static let accountsPath = DBusObjectPath(rawValue: "/org/freedesktop/Accounts")!

    public static let accountsInterface = DBusInterface(rawValue: "org.freedesktop.Accounts")!

    public static let accountInterface = DBusInterface(rawValue: "org.freedesktop.Accounts.User")!

    public static let systemdName = DBusBusName(rawValue: "org.freedesktop.systemd1")!

    public static let systemdPath = DBusObjectPath(rawValue: "/org/freedesktop/systemd1")!

    public static let systemdInterface = DBusInterface(rawValue: "org.freedesktop.systemd1.Manager")!

    public static let systemdUnitInterface = DBusInterface(rawValue: "org.freedesktop.systemd1.Unit")!

    // MARK: Hostname

    public static let hostnameName = DBusBusName(rawValue: "org.freedesktop.hostname1")!

    public static let hostnamePath = DBusObjectPath(rawValue: "/org/freedesktop/hostname1")!

    public static let hostnameInterface = DBusInterface(rawValue: "org.freedesktop.hostname1")!
}

/// What the system bus's clients share.
enum SystemBusConnection {

    /// Connects to the system bus, or to the bus at `address`.
    static func connect(address: String?) async throws -> DBusConnection {
        do {
            if let address {
                return try await DBusConnection.connect(to: address)
            }
            return try await DBusConnection.connect(to: .system)
        } catch {
            throw DesktopSettingsClient.Failure.noBus
        }
    }

    /// Something each time a signal matching any of the rules is heard:
    /// when to read a service again.
    static func changes(on connection: DBusConnection, matching rules: [DBusMatchRule]) async -> AsyncStream<Void> {
        var streams: [AsyncStream<DBusMessage>] = []
        for rule in rules {
            if let stream = try? await connection.signals(matching: rule) {
                streams.append(stream)
            }
        }
        let heard = streams
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let tasks = heard.map { stream in
                Task {
                    for await _ in stream {
                        continuation.yield()
                    }
                }
            }
            continuation.onTermination = { _ in tasks.forEach { $0.cancel() } }
        }
    }

    /// Signals from under a path. A service's signals are told by where
    /// they come from, not by its name: a message says its sender's unique
    /// name, which a rule naming the service wouldn't match.
    static func under(_ path: DBusObjectPath) -> DBusMatchRule {
        DBusMatchRule(type: .signal, pathNamespace: path)
    }

    static func paths(_ argument: DBusMessageArgument?) -> [DBusObjectPath] {
        guard case let .array(array)? = argument else { return [] }
        return array.compactMap { element in
            guard case let .objectPath(path) = element else { return nil }
            return path
        }
    }
}

#endif
