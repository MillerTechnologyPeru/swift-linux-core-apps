//
//  SecureShellClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif
import Foundation

/// Whether others can log in to the computer over the network: its Secure
/// Shell server, which systemd runs, or `sshctl` where there's no systemd.
public final class SecureShellClient: Sendable {

    /// Where the system ships it: `sshctl` prints "on" or "off", and
    /// `sshctl on` or `sshctl off` turns the server on or off, now and each
    /// time the computer starts. It asks for no password.
    static let helper = "/usr/bin/sshctl"

    /// What distributions call the server.
    static let services = ["ssh.service", "sshd.service"]

    /// What starts it as someone connects, where that's how it's done.
    static let sockets = ["ssh.socket", "sshd.socket"]

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    public static func connect(address: String? = nil) async throws -> SecureShellClient {
        SecureShellClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    /// Whether it's on, or `nil` when there's no server here, or no systemd
    /// to run it.
    public func read() async -> Bool? {
        guard let service = await service() else { return await Self.readHelper() }
        for unit in [service] + Self.sockets {
            if await isActive(unit) { return true }
        }
        return false
    }

    /// Turns it on or off, now and each time the computer starts.
    public func set(_ isOn: Bool) async throws {
        guard let service = await service() else { return try await Self.setHelper(isOn) }
        if isOn {
            try await call("EnableUnitFiles", [SettingValue.strings([service]).argument, .boolean(false), .boolean(true)])
            try await call("StartUnit", [.string(service), .string("replace")])
        } else {
            var units = [service]
            for socket in Self.sockets where await isActive(socket) {
                units.append(socket)
            }
            try await call("DisableUnitFiles", [SettingValue.strings(units).argument, .boolean(false)])
            // The socket first, which would start it again.
            for unit in units.reversed() {
                try await call("StopUnit", [.string(unit), .string("replace")])
            }
        }
    }

    /// The server's name here. One name may be another's, which can't be
    /// turned on by it.
    private func service() async -> String? {
        for service in Self.services {
            let reply = try? await connection.callMethod(
                destination: SystemBus.systemdName, path: SystemBus.systemdPath, interface: SystemBus.systemdInterface,
                method: DBusMember(rawValue: "GetUnitFileState")!, arguments: [.string(service)]
            )
            if let state = reply?.first?.stringValue, !["alias", "masked", "bad", "not-found", ""].contains(state) {
                return service
            }
        }
        return nil
    }

    private func isActive(_ unit: String) async -> Bool {
        guard let reply = try? await connection.callMethod(
            destination: SystemBus.systemdName, path: SystemBus.systemdPath, interface: SystemBus.systemdInterface,
            method: DBusMember(rawValue: "GetUnit")!, arguments: [.string(unit)]
        ), case let .objectPath(path)? = reply.first else { return false }
        let state = try? await connection.getProperty(
            destination: SystemBus.systemdName, path: path, interface: SystemBus.systemdUnitInterface, name: "ActiveState"
        )
        return ["active", "activating", "reloading"].contains(state?.stringValue)
    }

    private func call(_ method: String, _ arguments: [DBusMessageArgument]) async throws {
        try await connection.callAsking(
            destination: SystemBus.systemdName, path: SystemBus.systemdPath, interface: SystemBus.systemdInterface,
            method: method, arguments: arguments
        )
    }

    #else

    public static func connect(address: String? = nil) async throws -> SecureShellClient {
        SecureShellClient()
    }

    public func close() async { }

    public func read() async -> Bool? { await Self.readHelper() }

    public func set(_ isOn: Bool) async throws { try await Self.setHelper(isOn) }

    #endif

    /// Whether `sshctl` says it's on, or `nil` when there's none.
    static func readHelper() async -> Bool? {
        guard let (status, output) = await runHelper([]), status == 0 else { return nil }
        switch output.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "on": return true
        case "off": return false
        default: return nil
        }
    }

    static func setHelper(_ isOn: Bool) async throws {
        guard let (status, output) = await runHelper([isOn ? "on" : "off"]) else {
            throw SystemChangeFailure.unavailable
        }
        guard status == 0 else {
            let reason = output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw reason.isEmpty ? SystemChangeFailure.notAllowed : .refused(reason)
        }
    }

    /// Its exit status and what it wrote, or `nil` when it isn't here.
    private static func runHelper(_ arguments: [String]) async -> (Int32, String)? {
        #if os(Linux)
        guard FileManager.default.isExecutableFile(atPath: helper) else { return nil }
        return await Task.detached {
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: helper)
            process.arguments = arguments
            process.environment = ["PATH": "/usr/sbin:/usr/bin:/sbin:/bin"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = output
            do {
                try process.run()
            } catch {
                return nil
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
        #else
        return nil
        #endif
    }
}
