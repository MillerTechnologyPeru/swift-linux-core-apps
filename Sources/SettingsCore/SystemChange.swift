//
//  SystemChange.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif
import HardwareKitDBus

#if canImport(DBus)

extension DBusConnection {

    /// Calls a method that may first ask the user for a password, which the
    /// desktop does in a dialog of its own. So it waits as long as someone
    /// takes to type one.
    @discardableResult
    func callAsking(
        destination: DBusBusName,
        path: DBusObjectPath,
        interface: DBusInterface,
        method: String,
        arguments: [DBusMessageArgument] = []
    ) async throws -> [DBusMessageArgument] {
        let message = DBusMessage(
            type: .methodCall,
            flags: .allowInteractiveAuthorization,
            path: path,
            interface: interface,
            member: DBusMember(rawValue: method)!,
            destination: destination,
            arguments: arguments
        )
        do {
            return try await send(message, timeout: .seconds(300)).arguments
        } catch {
            throw SystemChangeFailure(error)
        }
    }
}

#endif
