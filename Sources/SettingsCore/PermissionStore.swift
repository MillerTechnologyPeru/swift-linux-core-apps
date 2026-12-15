//
//  PermissionStore.swift
//  CoreApps
//

import Foundation

#if canImport(DBus)
import DBus
#endif

/// Something an app in a sandbox asks the desktop for, which it was
/// allowed or refused.
public enum AppPermission: String, CaseIterable, Hashable, Sendable, Identifiable {

    case camera, microphone, speakers, location, background, screenshot, wallpaper

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .camera: "Camera"
        case .microphone: "Microphone"
        case .speakers: "Speakers"
        case .location: "Location"
        case .background: "Run in the Background"
        case .screenshot: "Take Screenshots"
        case .wallpaper: "Change the Wallpaper"
        }
    }

    /// The portals' table it's in. Its ID there is its own name.
    var table: String {
        switch self {
        case .camera, .microphone, .speakers: "devices"
        case .location, .background, .screenshot, .wallpaper: rawValue
        }
    }

    /// Whether what the store has for an app allows it, or nil when the
    /// app is still to be asked about.
    func isAllowed(_ permissions: [String]) -> Bool? {
        guard let first = permissions.first else { return nil }
        if self == .location { return first != "NONE" }
        return switch first {
        case "yes": true
        case "no": false
        default: nil
        }
    }

    /// What the store keeps. Location has how exactly, and when it was
    /// last used.
    func permissions(allowing isAllowed: Bool) -> [String] {
        if self == .location { return [isAllowed ? "EXACT" : "NONE", "0"] }
        return [isAllowed ? "yes" : "no"]
    }
}

/// What each app was allowed and refused, by app ID.
public typealias AppPermissions = [String: [AppPermission: Bool]]

/// The desktop portals' permission store, which the portals keep the
/// answers to their questions in.
public final class PermissionStore: Sendable {

    #if canImport(DBus)

    static let name = DBusBusName(rawValue: "org.freedesktop.impl.portal.PermissionStore")!

    static let path = DBusObjectPath(rawValue: "/org/freedesktop/impl/portal/PermissionStore")!

    static let interface = DBusInterface(rawValue: "org.freedesktop.impl.portal.PermissionStore")!

    private let connection: DBusConnection

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the session bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> PermissionStore {
        do {
            if let address {
                return PermissionStore(connection: try await DBusConnection.connect(to: address))
            }
            return PermissionStore(connection: try await DBusConnection.connect(to: .session))
        } catch {
            throw DesktopSettingsClient.Failure.noBus
        }
    }

    public func close() async {
        await connection.close()
    }

    /// What every app was allowed and refused. Nothing, where no store is.
    public func read() async -> AppPermissions {
        var all: AppPermissions = [:]
        for permission in AppPermission.allCases {
            // One nobody was asked for isn't in the store.
            guard let reply = try? await connection.callMethod(
                destination: Self.name, path: Self.path, interface: Self.interface,
                method: DBusMember(rawValue: "Lookup")!,
                arguments: [.string(permission.table), .string(permission.rawValue)],
                timeout: .seconds(5)
            ), case let .dictionary(apps)? = reply.first else { continue }
            for entry in apps {
                // What was asked for outside a sandbox is under no name.
                guard let app = entry.key.stringValue, !app.isEmpty, case let .array(values) = entry.value,
                      let isAllowed = permission.isAllowed(values.compactMap(\.stringValue))
                else { continue }
                all[app, default: [:]][permission] = isAllowed
            }
        }
        return all
    }

    /// Allows an app something, or refuses it.
    public func set(_ permission: AppPermission, for app: String, to isAllowed: Bool) async throws {
        let values = permission.permissions(allowing: isAllowed).map { DBusMessageArgument.string($0) }
        _ = try await connection.callMethod(
            destination: Self.name, path: Self.path, interface: Self.interface,
            method: DBusMember(rawValue: "SetPermission")!,
            arguments: [
                .string(permission.table), .boolean(true), .string(permission.rawValue), .string(app),
                .array(DBusMessageArgument.Array(type: .string, values)!),
            ]
        )
    }

    #else

    public static func connect(address: String? = nil) async throws -> PermissionStore {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> AppPermissions { [:] }

    public func set(_ permission: AppPermission, for app: String, to isAllowed: Bool) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    #endif
}
