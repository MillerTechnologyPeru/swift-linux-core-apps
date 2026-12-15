//
//  UsersClient.swift
//  CoreApps
//

import Foundation
#if canImport(DBus)
import DBus
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// The people who can log in, through the accounts service (accountsservice)
/// on the system bus: listed, changed, added and removed.
public final class UsersClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    public static func connect(address: String? = nil) async throws -> UsersClient {
        UsersClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    /// Everyone, whoever asks first, or `nil` when the service isn't there.
    public func read(current: UInt32 = getuid()) async -> [UserAccount]? {
        guard let reply = try? await connection.callMethod(
            destination: SystemBus.accountsName, path: SystemBus.accountsPath, interface: SystemBus.accountsInterface,
            method: DBusMember(rawValue: "ListCachedUsers")!
        ) else { return nil }
        var paths = SystemBusConnection.paths(reply.first)
        // Not among them when they're one of the system's own.
        if let own = try? await path(of: current), !paths.contains(own) {
            paths.append(own)
        }
        var users: [UserAccount] = []
        for path in paths {
            if let properties = try? await connection.getAllProperties(
                destination: SystemBus.accountsName, path: path, interface: SystemBus.accountInterface
            ), let user = Self.user(properties) {
                users.append(user)
            }
        }
        return users.sorted { ($0.id == current ? 0 : 1, $0.title, $0.id) < ($1.id == current ? 0 : 1, $1.title, $1.id) }
    }

    /// Something each time someone's added, removed or changed.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            SystemBusConnection.under(SystemBus.accountsPath),
            .nameOwnerChanged(name: SystemBus.accountsName),
        ])
    }

    static func user(_ properties: [String: DBusMessageArgument]) -> UserAccount? {
        guard case let .uint64(id)? = properties["Uid"], let name = properties["UserName"]?.stringValue else { return nil }
        var user = UserAccount(id: UInt32(clamping: id), name: name, fullName: properties["RealName"]?.stringValue ?? "")
        user.isAdministrator = properties["AccountType"] == .int32(1)
        if let file = properties["IconFile"]?.stringValue, !file.isEmpty, FileManager.default.isReadableFile(atPath: file) {
            user.picture = URL(fileURLWithPath: file)
        }
        if case let .int32(mode)? = properties["PasswordMode"] {
            user.password = UserAccount.Password(rawValue: mode) ?? .set
        }
        return user
    }

    // MARK: Changing

    public func setFullName(_ name: String, of user: UserAccount) async throws {
        try await call("SetRealName", [.string(name)], on: user)
    }

    public func setAdministrator(_ isOne: Bool, _ user: UserAccount) async throws {
        try await call("SetAccountType", [.int32(isOne ? 1 : 0)], on: user)
    }

    /// Gives someone a picture, which the service copies, or takes it away.
    public func setPicture(_ picture: Data?, of user: UserAccount) async throws {
        guard let picture else {
            return try await call("SetIconFile", [.string("")], on: user)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("picture-\(UUID().uuidString).png")
        try picture.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try await call("SetIconFile", [.string(file.path)], on: user)
    }

    /// Gives someone a password, or has them choose one as they next log
    /// in.
    public func setPassword(_ password: String?, of user: UserAccount) async throws {
        if let password {
            let hash = await Task.detached { PasswordHash.make(password) }.value
            try await call("SetPassword", [.string(hash), .string("")], on: user)
        } else {
            try await call("SetPasswordMode", [.int32(UserAccount.Password.chosenAtLogin.rawValue)], on: user)
        }
    }

    /// Adds someone, with a password or to choose one as they log in.
    public func add(name: String, fullName: String, isAdministrator: Bool, password: String?) async throws {
        let reply = try await connection.callAsking(
            destination: SystemBus.accountsName, path: SystemBus.accountsPath, interface: SystemBus.accountsInterface,
            method: "CreateUser", arguments: [.string(name), .string(fullName), .int32(isAdministrator ? 1 : 0)]
        )
        guard case let .objectPath(path)? = reply.first, let properties = try? await connection.getAllProperties(
            destination: SystemBus.accountsName, path: path, interface: SystemBus.accountInterface
        ), let user = Self.user(properties) else {
            throw SystemChangeFailure.refused("\(name) was added, but has no password yet.")
        }
        try await setPassword(password, of: user)
    }

    /// Removes someone, and their files if they're to go too.
    public func remove(_ user: UserAccount, withFiles: Bool) async throws {
        try await connection.callAsking(
            destination: SystemBus.accountsName, path: SystemBus.accountsPath, interface: SystemBus.accountsInterface,
            method: "DeleteUser", arguments: [.int64(Int64(user.id)), .boolean(withFiles)]
        )
    }

    private func path(of id: UInt32) async throws -> DBusObjectPath {
        let reply = try await connection.callMethod(
            destination: SystemBus.accountsName, path: SystemBus.accountsPath, interface: SystemBus.accountsInterface,
            method: DBusMember(rawValue: "FindUserById")!, arguments: [.int64(Int64(id))]
        )
        guard case let .objectPath(path)? = reply.first else { throw SystemChangeFailure.unavailable }
        return path
    }

    private func call(_ method: String, _ arguments: [DBusMessageArgument], on user: UserAccount) async throws {
        let path: DBusObjectPath
        do {
            path = try await self.path(of: user.id)
        } catch {
            throw SystemChangeFailure(error)
        }
        try await connection.callAsking(
            destination: SystemBus.accountsName, path: path, interface: SystemBus.accountInterface,
            method: method, arguments: arguments
        )
    }

    #else

    public static func connect(address: String? = nil) async throws -> UsersClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read(current: UInt32 = getuid()) async -> [UserAccount]? { nil }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func setFullName(_ name: String, of user: UserAccount) async throws { throw SystemChangeFailure.unavailable }

    public func setAdministrator(_ isOne: Bool, _ user: UserAccount) async throws { throw SystemChangeFailure.unavailable }

    public func setPicture(_ picture: Data?, of user: UserAccount) async throws { throw SystemChangeFailure.unavailable }

    public func setPassword(_ password: String?, of user: UserAccount) async throws { throw SystemChangeFailure.unavailable }

    public func add(name: String, fullName: String, isAdministrator: Bool, password: String?) async throws {
        throw SystemChangeFailure.unavailable
    }

    public func remove(_ user: UserAccount, withFiles: Bool) async throws { throw SystemChangeFailure.unavailable }

    #endif
}
