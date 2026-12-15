//
//  DisplayClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// The screens over the session bus: read, followed, turned and
/// scaled through
/// swift-linux-shell's window server, which keeps how they're arranged.
public final class DisplayClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the session bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> DisplayClient {
        do {
            if let address {
                return DisplayClient(connection: try await DBusConnection.connect(to: address))
            }
            return DisplayClient(connection: try await DBusConnection.connect(to: .session))
        } catch {
            throw DesktopSettingsClient.Failure.noBus
        }
    }

    public func close() async {
        await connection.close()
    }

    /// The screens now, in the order the window server found them, or
    /// `nil` when it isn't running or is one from before it served them.
    public func read() async -> [Display]? {
        guard let reply = try? await connection.callMethod(
            destination: DesktopBus.windowServerName,
            path: DesktopBus.windowServerPath,
            interface: DesktopBus.windowServerInterface,
            method: DesktopBus.getScreens,
            timeout: .seconds(5)
        ) else { return nil }
        return Self.displays(reply)
    }

    /// Something each time a screen comes, goes or is arranged, or the
    /// window server starts or stops: when to read again.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            .signal(
                interface: DesktopBus.windowServerInterface,
                member: DesktopBus.screensChanged,
                path: DesktopBus.windowServerPath
            ),
            .nameOwnerChanged(name: DesktopBus.windowServerName),
        ])
    }

    /// Turns a screen. Throws the window server's error when the screen
    /// can't be turned.
    public func rotate(_ name: String, to rotation: DisplayRotation) async throws {
        try await change(name, method: DesktopBus.rotateScreen, to: .uint32(rotation.rawValue))
    }

    /// Scales a screen, to one of its choices. Throws the window server's
    /// error when it can't have that one.
    public func scale(_ name: String, to scale: Double) async throws {
        try await change(name, method: DesktopBus.scaleScreen, to: .double(scale))
    }

    private func change(_ name: String, method: DBusMember, to value: DBusMessageArgument) async throws {
        try await connection.callMethod(
            destination: DesktopBus.windowServerName,
            path: DesktopBus.windowServerPath,
            interface: DesktopBus.windowServerInterface,
            method: method,
            arguments: [.string(name), value],
            timeout: .seconds(5)
        )
    }

    /// The screens from `GetScreens`' reply, `a(ssiiudadd)`.
    static func displays(_ arguments: [DBusMessageArgument]) -> [Display]? {
        guard case let .array(list)? = arguments.first else { return nil }
        return list.compactMap { screen in
            guard case let .struct(structure) = screen else { return nil }
            let fields = Array(structure)
            guard fields.count >= 8,
                  case let .string(name) = fields[0],
                  case let .string(model) = fields[1],
                  case let .int32(width) = fields[2],
                  case let .int32(height) = fields[3],
                  case let .uint32(degrees) = fields[4],
                  case let .double(scale) = fields[5],
                  case let .array(choices) = fields[6],
                  case let .double(automatic) = fields[7]
            else { return nil }
            return Display(
                name: name,
                model: model,
                pixelWidth: Int(width),
                pixelHeight: Int(height),
                rotation: DisplayRotation(rawValue: degrees) ?? .none,
                scale: scale,
                scaleChoices: choices.compactMap { choice in
                    if case let .double(value) = choice { value } else { nil }
                },
                automaticScale: automatic
            )
        }
    }

    #else

    /// This platform has no D-Bus, so there's no window server to ask.
    public static func connect(address: String? = nil) async throws -> DisplayClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> [Display]? {
        nil
    }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func rotate(_ name: String, to rotation: DisplayRotation) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func scale(_ name: String, to scale: Double) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    #endif
}
