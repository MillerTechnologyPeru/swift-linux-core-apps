//
//  AppsTests.swift
//  CoreApps
//
//  What apps may do: notify, use what the portals guard, and start when
//  media is put in.
//

import FilesCore
import Foundation
import Testing
@testable import SettingsCore

#if canImport(DBus)
import DBus
#endif

@Test func notificationRulesAreLists() {
    var values = DesktopValues()
    #expect(values.isOn(.shows, for: "mail") && values.isOn(.lockScreen, for: "mail"))
    #expect(!values.isOn(.lockScreenDetails, for: "mail"))
    values[AppNotificationRule.sounds.key] = ["chat"]
    #expect(values.apps(.sounds, setting: false, for: "mail") == ["chat", "mail"])
    #expect(values.apps(.sounds, setting: true, for: "chat") == [])
    #expect(values.apps(.lockScreenDetails, setting: true, for: "mail") == ["mail"])
    // What follows from another that's off does nothing.
    values[AppNotificationRule.shows.key] = ["mail"]
    #expect(!values.isInEffect(.banners, for: "mail") && values.isInEffect(.shows, for: "mail"))
    #expect(values.isInEffect(.lockScreen, for: "chat"))
    values[.notifiesOnLockScreen] = false
    #expect(!values.isInEffect(.lockScreenDetails, for: "chat"))
}

@Test func mediaIsDoneAsSet() throws {
    var values = DesktopValues()
    #expect(values.action(for: .photos) == .ask)
    values[.mediaStartingApp] = [MediaKind.photos.type, "x-content/other"]
    #expect(values.action(for: .photos) == .startApp)
    #expect(values.action(for: nil) == .ask)
    let changes = values.lists(setting: .openFolder, for: .photos)
    #expect(changes.map(\.key) == [.mediaOpeningFolder, .mediaStartingApp])
    #expect(changes.map(\.types) == [[MediaKind.photos.type], ["x-content/other"]])
    for change in changes { values[change.key] = change.types }
    #expect(values.action(for: .photos) == .openFolder)
    #expect(values.lists(setting: .openFolder, for: .photos).isEmpty)
    values[.neverAsksAboutMedia] = true
    #expect(values.action(for: .photos) == .nothing)
}

@Test func mediaIsKnownByItsFolders() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("media-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("Music"), withIntermediateDirectories: true)
    #expect(MediaKind(in: folder) == nil)
    try Data().write(to: folder.appendingPathComponent("DCIM"))
    #expect(MediaKind(in: folder) == nil)
    try Data().write(to: folder.appendingPathComponent(".is_audio_player"))
    #expect(MediaKind(in: folder) == .player)
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("VIDEO_TS"), withIntermediateDirectories: true)
    #expect(MediaKind(in: folder) == .dvd)
}

@Test func cachesAreCleared() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    func app(_ source: Application.Source) -> Application {
        Application(id: "org.example.App", contents: "[Desktop Entry]\nType=Application\nName=App\n", file: home, source: source)!
    }
    let environment = ["HOME": home.path]
    let cache = home.appendingPathComponent(".var/app/org.example.App/cache/pictures")
    let data = home.appendingPathComponent(".var/app/org.example.App/data")
    for folder in [cache, data] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1000).write(to: folder.appendingPathComponent("file"))
    }
    let folders = try #require(AppDiskUse.folders(for: app(.flatpak), environment: environment))
    #expect(folders.cache.map(AppDiskUse.size) == [1000])
    try AppDiskUse.clearCache(of: app(.flatpak), environment: environment)
    #expect(folders.cache.map(AppDiskUse.size) == [0])
    #expect(folders.data.map(AppDiskUse.size) == [1000, 0])
    #expect(AppDiskUse.folders(for: app(.system), environment: environment) == nil)
    #expect(AppDiskUse.folders(for: app(.appRuntime), environment: environment)?.data.map(\.lastPathComponent) == ["org.example.App"])
}

#if canImport(DBus)

@Suite(.enabled(if: PrivateBus.isAvailable, "Needs dbus-daemon"), .serialized)
struct PermissionStoreTests {

    /// The portals' store, as xdg-permission-store keeps it.
    private actor Store {

        var tables: [String: [String: [String]]] = [
            "devices/camera": ["org.example.Chat": ["yes"], "": ["no"], "org.example.New": ["ask"]],
            "location/location": ["org.example.Map": ["NONE", "0"]],
        ]

        func set(_ key: String, _ app: String, _ values: [String]) {
            tables[key, default: [:]][app] = values
        }

        func lookup(_ key: String) throws -> [DBusMessageArgument] {
            guard let apps = tables[key] else {
                throw DBusError(name: DBusError.Name(rawValue: "org.freedesktop.portal.Error.NotFound")!, message: "No entry for \(key)")
            }
            let entries = apps.sorted { $0.key < $1.key }.map { app, values in
                DBusMessageArgument.Dictionary.Entry(
                    key: .string(app), value: .array(DBusMessageArgument.Array(type: .string, values.map { .string($0) })!)
                )
            }
            return [
                .dictionary(DBusMessageArgument.Dictionary(keyType: .string, valueType: .array(.string), entries)!),
                .variant(.init(.byte(0))),
            ]
        }
    }

    @Test func readsAndChangesPermissions() async throws {
        let bus = try await PrivateBus.start()
        defer { bus.stop() }
        let service = try await DBusConnection.connect(to: bus.address)
        let kept = Store()
        await service.export(DBusExportedObject([DBusInterfaceImplementation(name: PermissionStore.interface, methods: [
            .init(
                name: DBusMember(rawValue: "Lookup")!, inputSignature: DBusSignature(rawValue: "ss")!,
                outputSignature: DBusSignature(rawValue: "a{sas}v")!, inputNames: ["table", "id"], outputNames: ["permissions", "data"]
            ) { call in
                try await kept.lookup("\(call.arguments[0].stringValue!)/\(call.arguments[1].stringValue!)")
            },
            .init(
                name: DBusMember(rawValue: "SetPermission")!, inputSignature: DBusSignature(rawValue: "sbssas")!,
                inputNames: ["table", "create", "id", "app", "permissions"]
            ) { call in
                guard case let .array(values) = call.arguments[4] else { return [] }
                await kept.set(
                    "\(call.arguments[0].stringValue!)/\(call.arguments[2].stringValue!)",
                    call.arguments[3].stringValue!, values.compactMap(\.stringValue)
                )
                return []
            },
        ])]), at: PermissionStore.path)
        _ = try await service.requestName(PermissionStore.name)

        let store = try await PermissionStore.connect(address: bus.address)
        #expect(await store.read() == ["org.example.Chat": [.camera: true], "org.example.Map": [.location: false]])
        try await store.set(.camera, for: "org.example.Chat", to: false)
        try await store.set(.location, for: "org.example.Map", to: true)
        try await store.set(.background, for: "org.example.Chat", to: true)
        #expect(await store.read() == [
            "org.example.Chat": [.camera: false, .background: true], "org.example.Map": [.location: true],
        ])
        #expect(await kept.tables["location/location"]?["org.example.Map"] == ["EXACT", "0"])
        await store.close()
        await service.close()
    }
}

#endif
