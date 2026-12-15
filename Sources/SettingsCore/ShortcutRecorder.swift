//
//  ShortcutRecorder.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// Choosing keys by pressing them, through swift-linux-shell's window
/// server: it has the keyboard, so it can take keys that are a shortcut
/// already.
public enum ShortcutRecorder {

    /// Waits for keys that can be a shortcut to be pressed. `nil` when
    /// Escape is pressed, or nothing is for a while. Throws when the window
    /// server isn't there to ask.
    public static func record(address: String? = nil) async throws -> ShortcutKeys? {
        #if canImport(DBus)
        let connection: DBusConnection
        do {
            if let address {
                connection = try await DBusConnection.connect(to: address)
            } else {
                connection = try await DBusConnection.connect(to: .session)
            }
        } catch {
            throw DesktopSettingsClient.Failure.noBus
        }
        do {
            let reply = try await connection.callMethod(
                destination: DesktopBus.windowServerName,
                path: DesktopBus.windowServerPath,
                interface: DesktopBus.windowServerInterface,
                method: DesktopBus.recordShortcut,
                // Longer than the window server waits.
                timeout: .seconds(30)
            )
            await connection.close()
            guard case let .string(keys)? = reply.first, !keys.isEmpty else { return nil }
            return ShortcutKeys(keys)
        } catch {
            await connection.close()
            throw error
        }
        #else
        throw DesktopSettingsClient.Failure.noBus
        #endif
    }
}
