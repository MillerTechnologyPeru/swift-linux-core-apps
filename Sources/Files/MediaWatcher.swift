//
//  MediaWatcher.swift
//  CoreApps
//

// UDisks and the desktop's settings are Linux's: only on Cacao.
#if Native

import DBus
import FilesCore
import FilesVolumes
import Foundation
import SettingsCore

/// Mounts disks and cards as they're put in, and does what the settings
/// have done about what's on them. The desktop runs it, so there's one.
@MainActor
final class MediaWatcher {

    static let shared = MediaWatcher()

    private var isRunning = false

    /// Shows a folder in a window of this program, where no app is chosen
    /// for folders.
    private var show: (URL) -> Void = { _ in }

    /// The volumes there already.
    private var known = Set<String>()

    /// Runs until the session ends. Without UDisks it does nothing.
    func run(show: @escaping (URL) -> Void) async {
        guard !isRunning else { return }
        self.show = show
        isRunning = true
        defer { isRunning = false }
        do {
            let client = try await FilesVolumes.UDisksClient.system()
            // Heard from before the first reading, so none is missed.
            let changes = try await client.changes()
            known = Set(try await client.volumes().map(\.id))
            for await _ in changes {
                guard let volumes = try? await client.volumes() else { continue }
                let arrived = DiskVolume.arrived(volumes, since: known)
                // One taken out is new when it's back.
                known = Set(volumes.map(\.id))
                for volume in arrived {
                    Task { await self.arrived(volume, client: client) }
                }
            }
        } catch {
            print("[Files] Disks put in aren't watched: \(error.localizedDescription)")
        }
    }

    private func arrived(_ volume: DiskVolume, client: FilesVolumes.UDisksClient) async {
        // As the settings are now; there's no need to follow them.
        guard let settings = try? await DesktopSettingsClient.connect() else { return }
        let values = await settings.read().appearance.values
        await settings.close()
        guard values[.mountsMedia] != false else { return }
        let folder: URL
        if let mounted = volume.mountURL {
            folder = mounted
        } else {
            do {
                folder = try await client.mount(volume)
            } catch {
                print("[Files] \(volume.name) wasn't mounted: \(error.localizedDescription)")
                return
            }
        }
        let kind = await Task.detached { MediaKind(in: folder) }.value
        switch values.action(for: kind) {
        case .nothing: break
        case .openFolder: open(folder, with: nil)
        case .startApp: open(folder, with: kind)
        case .ask: await ask(about: volume, at: folder, kind: kind)
        }
    }

    /// Opens the folder in the app for the kind of media, or in the file
    /// manager.
    private func open(_ folder: URL, with kind: MediaKind?) {
        let defaults = DefaultApps.current()
        guard let app = kind.flatMap({ defaults.app(for: $0.type) }) ?? defaults.app(for: FileTypes.folder) else {
            show(folder)
            return
        }
        do {
            try Applications.launch(app, opening: [folder])
        } catch {
            print("[Files] \(folder.path) wasn't opened: \(error.localizedDescription)")
        }
    }

    /// Asks in a notification, whose buttons open it.
    private func ask(about volume: DiskVolume, at folder: URL, kind: MediaKind?) async {
        let app = kind.flatMap { DefaultApps.current().app(for: $0.type) }
        var actions = [("default", "Open Folder"), ("folder", "Open Folder")]
        if let app { actions.insert(("app", app.name), at: 1) }
        let body = switch kind {
        case .photos: "There are photos on it."
        case .player: "It's a music player."
        case .dvd: "It's a DVD video."
        case nil: "It's ready to use."
        }
        switch await DesktopQuestion.ask(summary: volume.name, body: body, actions: actions) {
        case "app": open(folder, with: kind)
        case "default", "folder": open(folder, with: nil)
        default: break
        }
    }
}

/// A notification with buttons, and which was chosen.
enum DesktopQuestion {

    static let name = DBusBusName(rawValue: "org.freedesktop.Notifications")!

    static let path = DBusObjectPath(rawValue: "/org/freedesktop/Notifications")!

    static let interface = DBusInterface(rawValue: "org.freedesktop.Notifications")!

    /// The key of the action chosen, or nil when it's closed without one.
    static func ask(summary: String, body: String, actions: [(key: String, title: String)]) async -> String? {
        guard let connection = try? await DBusConnection.connect(to: .session) else { return nil }
        defer { Task { await connection.close() } }
        guard let signals = try? await connection.signals(matching: DBusMatchRule(type: .signal, interface: interface, path: path)),
              let reply = try? await connection.callMethod(
                  destination: name, path: path, interface: interface, method: DBusMember(rawValue: "Notify")!,
                  arguments: [
                      .string("Files"), .uint32(0), .string("drive-removable-media"), .string(summary), .string(body),
                      .array(DBusMessageArgument.Array(type: .string, actions.flatMap { [.string($0.key), .string($0.title)] })!),
                      .dictionary(DBusMessageArgument.Dictionary(keyType: .string, valueType: .variant, [
                          .init(key: .string("desktop-entry"), value: .variant(.init(.string("org.pureswift.files")))),
                      ])!),
                      .int32(-1),
                  ]
              ), case let .uint32(id)? = reply.first
        else { return nil }
        for await signal in signals {
            guard case let .uint32(which)? = signal.arguments.first, which == id else { continue }
            switch signal.member?.rawValue {
            case "ActionInvoked": return signal.arguments.dropFirst().first?.stringValue
            case "NotificationClosed": return nil
            default: continue
            }
        }
        return nil
    }
}

#endif
