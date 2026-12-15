//
//  PointingDeviceClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// A kind of device that moves the pointer.
public enum PointingDevice: String, CaseIterable, Hashable, Sendable {

    case mouse

    case touchpad

    case pointingStick = "pointing-stick"
}

/// The pointing devices connected, over the session bus from
/// swift-linux-shell's window server.
public final class PointingDeviceClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the session bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> PointingDeviceClient {
        do {
            if let address {
                return PointingDeviceClient(connection: try await DBusConnection.connect(to: address))
            }
            return PointingDeviceClient(connection: try await DBusConnection.connect(to: .session))
        } catch {
            throw DesktopSettingsClient.Failure.noBus
        }
    }

    public func close() async {
        await connection.close()
    }

    /// The kinds connected now, or `nil` when the window server isn't
    /// running or is one from before it told them.
    public func read() async -> Set<PointingDevice>? {
        guard let reply = try? await connection.callMethod(
            destination: DesktopBus.windowServerName,
            path: DesktopBus.windowServerPath,
            interface: DesktopBus.windowServerInterface,
            method: DesktopBus.getPointingDevices,
            timeout: .seconds(5)
        ), let first = reply.first, case let .strings(names)? = SettingValue(first) else { return nil }
        return Set(names.compactMap(PointingDevice.init))
    }

    /// Something each time the kinds may have changed: when to read again.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            .signal(
                interface: DesktopBus.windowServerInterface,
                member: DesktopBus.pointingDevicesChanged,
                path: DesktopBus.windowServerPath
            ),
            .nameOwnerChanged(name: DesktopBus.windowServerName),
        ])
    }

    #else

    /// This platform has no D-Bus, so there's no window server to ask.
    public static func connect(address: String? = nil) async throws -> PointingDeviceClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> Set<PointingDevice>? {
        nil
    }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    #endif
}
