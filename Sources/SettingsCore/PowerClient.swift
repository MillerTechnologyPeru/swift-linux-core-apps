//
//  PowerClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// The computer's power on the system bus: its battery from UPower, and
/// its power modes from power-profiles-daemon, read, followed and chosen.
public final class PowerClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the system bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> PowerClient {
        PowerClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    /// Power as it is now. What isn't running has nothing to say: no
    /// battery, or no modes.
    public func read() async -> PowerState {
        let battery = try? await connection.getAllProperties(
            destination: SystemBus.batteryName,
            path: SystemBus.batteryPath,
            interface: SystemBus.batteryInterface
        )
        let profiles = try? await connection.getAllProperties(
            destination: SystemBus.powerProfilesName,
            path: SystemBus.powerProfilesPath,
            interface: SystemBus.powerProfilesInterface
        )
        return Self.state(battery: battery ?? [:], profiles: profiles ?? [:])
    }

    /// Something each time the battery or the modes change: when to read
    /// again.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            .propertiesChanged(path: SystemBus.batteryPath),
            .propertiesChanged(path: SystemBus.powerProfilesPath),
            .nameOwnerChanged(name: SystemBus.powerProfilesName),
            .nameOwnerChanged(name: SystemBus.batteryName),
        ])
    }

    /// Chooses a power mode. polkit may refuse it for a session that isn't
    /// at the computer.
    public func select(_ mode: PowerMode) async throws {
        try await connection.setProperty(
            destination: SystemBus.powerProfilesName,
            path: SystemBus.powerProfilesPath,
            interface: SystemBus.powerProfilesInterface,
            name: "ActiveProfile",
            value: .string(mode.rawValue)
        )
    }

    /// Power from the display device's properties and the daemon's.
    static func state(battery: [String: DBusMessageArgument], profiles: [String: DBusMessageArgument]) -> PowerState {
        var modes: [PowerMode] = []
        if case let .array(list)? = profiles["Profiles"] {
            for profile in list {
                guard case let .dictionary(entries) = profile else { continue }
                for entry in entries where entry.key.stringValue == "Profile" {
                    var value = entry.value
                    if case let .variant(variant) = value {
                        value = variant.element
                    }
                    if let name = value.stringValue, let mode = PowerMode(rawValue: name) {
                        modes.append(mode)
                    }
                }
            }
        }
        var state = PowerState(
            modes: modes,
            activeMode: profiles["ActiveProfile"]?.stringValue.flatMap(PowerMode.init(rawValue:)),
            degraded: profiles["PerformanceDegraded"]?.stringValue ?? ""
        )
        // 2 is a battery and 3 a UPS; the display device of a computer
        // with neither has type 0.
        if case let .boolean(isPresent)? = battery["IsPresent"], isPresent,
           case let .uint32(type)? = battery["Type"], type == 2 || type == 3 {
            var found = Battery(percentage: 0)
            if case let .double(value)? = battery["Percentage"] {
                found = Battery(percentage: value)
            }
            if case let .uint32(value)? = battery["State"] {
                found.charge = Battery.Charge(rawValue: value) ?? .unknown
            }
            if case let .int64(value)? = battery["TimeToEmpty"] {
                found.secondsToEmpty = value
            }
            if case let .int64(value)? = battery["TimeToFull"] {
                found.secondsToFull = value
            }
            state.battery = found
        }
        return state
    }

    #else

    /// This platform has no D-Bus, so there's nothing to ask.
    public static func connect(address: String? = nil) async throws -> PowerClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> PowerState {
        PowerState()
    }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func select(_ mode: PowerMode) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    #endif
}
