//
//  DisplayClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// The screens over the session bus: read, followed and arranged through
/// swift-linux-shell's window server, which keeps how they are.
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
        try await change(DesktopBus.rotateScreen, .string(name), .uint32(rotation.rawValue))
    }

    /// Scales a screen, to one of its choices. Throws the window server's
    /// error when it can't have that one.
    public func scale(_ name: String, to scale: Double) async throws {
        try await change(DesktopBus.scaleScreen, .string(name), .double(scale))
    }

    /// Has a screen show one of its modes. Throws when it can't.
    public func setMode(_ name: String, to mode: DisplayMode) async throws {
        try await change(
            DesktopBus.setScreenMode, .string(name),
            .int32(Int32(clamping: mode.width)), .int32(Int32(clamping: mode.height)), .uint32(UInt32(clamping: mode.refresh))
        )
    }

    /// Has a screen used as something else. Throws when it can't be, as the
    /// last one can't be turned off.
    public func use(_ display: Display, as use: DisplayUse) async throws {
        let name = DBusMessageArgument.string(display.name)
        switch use {
        case .off:
            try await change(DesktopBus.turnScreen, name, .boolean(false))
        case let .mirror(mirrored):
            if !display.isOn {
                try await change(DesktopBus.turnScreen, name, .boolean(true))
            }
            try await change(DesktopBus.mirrorScreen, name, .string(mirrored))
        case .main, .extended:
            if !display.isOn {
                try await change(DesktopBus.turnScreen, name, .boolean(true))
            } else if display.mirrored != nil {
                try await change(DesktopBus.mirrorScreen, name, .string(""))
            }
            if use == .main {
                try await change(DesktopBus.setPrimaryScreen, name)
            }
        }
    }

    /// Has a screen's rate vary with what's on it, or not.
    public func setVariableRefresh(_ name: String, to isOn: Bool) async throws {
        try await change(DesktopBus.setScreenVariableRefresh, .string(name), .boolean(isOn))
    }

    /// Moves screens' top left corners, by name.
    public func move(_ points: [String: (x: Int, y: Int)]) async throws {
        let places = points.compactMap { name, point in
            DBusMessageArgument.Structure([.string(name), .int32(Int32(clamping: point.x)), .int32(Int32(clamping: point.y))])
                .map(DBusMessageArgument.struct)
        }
        let type = DBusSignature.ValueType.struct(.init([.string, .int32, .int32])!)
        try await change(DesktopBus.moveScreens, .array(DBusMessageArgument.Array(type: type, places)!))
    }

    private func change(_ method: DBusMember, _ arguments: DBusMessageArgument...) async throws {
        try await connection.callMethod(
            destination: DesktopBus.windowServerName,
            path: DesktopBus.windowServerPath,
            interface: DesktopBus.windowServerInterface,
            method: method,
            arguments: arguments,
            timeout: .seconds(10)
        )
    }

    /// The screens from `GetScreens`' reply. One from before the window
    /// server arranged them has eight fields, and a later one may have more
    /// than these.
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
            var display = Display(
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
            display.takeArrangement(fields.dropFirst(8))
            return display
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

    public func setMode(_ name: String, to mode: DisplayMode) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func use(_ display: Display, as use: DisplayUse) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func setVariableRefresh(_ name: String, to isOn: Bool) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func move(_ points: [String: (x: Int, y: Int)]) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    #endif
}

#if canImport(DBus)

private extension Display {

    /// Takes where it is and what it shows, when the window server says.
    mutating func takeArrangement(_ fields: ArraySlice<DBusMessageArgument>) {
        let fields = Array(fields)
        guard fields.count >= 11,
              case let .int32(x) = fields[0], case let .int32(y) = fields[1],
              case let .int32(width) = fields[2], case let .int32(height) = fields[3],
              case let .uint32(refresh) = fields[4], case let .array(modes) = fields[5],
              case let .boolean(isOn) = fields[6], case let .boolean(isMain) = fields[7],
              case let .string(mirrored) = fields[8], case let .uint32(variableRefresh) = fields[9],
              case let .boolean(canBeTinted) = fields[10]
        else { return }
        self.x = Int(x)
        self.y = Int(y)
        self.width = Int(width)
        self.height = Int(height)
        self.refresh = Int(refresh)
        self.modes = modes.compactMap { mode in
            guard case let .struct(structure) = mode else { return nil }
            let fields = Array(structure)
            guard fields.count >= 4, case let .int32(width) = fields[0], case let .int32(height) = fields[1],
                  case let .uint32(refresh) = fields[2], case let .boolean(isPreferred) = fields[3]
            else { return nil }
            return DisplayMode(width: Int(width), height: Int(height), refresh: Int(refresh), isPreferred: isPreferred)
        }
        self.isOn = isOn
        self.isMain = isMain
        self.mirrored = mirrored.isEmpty ? nil : mirrored
        self.variableRefresh = VariableRefresh(rawValue: variableRefresh) ?? .unavailable
        self.canBeTinted = canBeTinted
        canBeArranged = true
    }
}

#endif
