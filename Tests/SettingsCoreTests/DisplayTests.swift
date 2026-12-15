//
//  DisplayTests.swift
//  CoreApps
//
//  Screens, and the client on a bus of its own with a fake window server,
//  as swift-linux-shell's CacaoWindowServer serves them.
//

import Testing
@testable import SettingsCore

#if canImport(DBus)
import DBus
#endif

@Test func displaysAreNamed() {
    let panel = Display(name: "eDP-1", model: "BOE 0x0BCA", pixelWidth: 1280, pixelHeight: 800)
    #expect(panel.isBuiltIn)
    #expect(panel.title == "Built-in Display")
    #expect(panel.detail == "eDP-1, 1280 × 800 pixels")
    let monitor = Display(name: "HDMI-A-1", model: "Dell U2415", pixelWidth: 1920, pixelHeight: 1200, rotation: .clockwise)
    #expect(!monitor.isBuiltIn)
    #expect(monitor.title == "Dell U2415")
    // One that doesn't say what it is goes by its connector.
    let unknown = Display(name: "Virtual-1", pixelWidth: 1280, pixelHeight: 800)
    #expect(unknown.title == "Virtual-1")
    #expect(unknown.detail == "1280 × 800 pixels")
}

@Test func rotationsAreInDegrees() {
    #expect(DisplayRotation.allCases.map(\.rawValue) == [0, 90, 180, 270])
    #expect(Set(DisplayRotation.allCases.map(\.title)).count == 4)
}

@Test func scalesAreInPercent() {
    var panel = Display(
        name: "eDP-1", pixelWidth: 1920, pixelHeight: 1200, scale: 4.0 / 3, scaleChoices: [1, 1.25, 4.0 / 3, 1.5], automaticScale: 1.5
    )
    #expect(panel.scales.map(panel.title(ofScale:)) == ["100%", "125%", "133%", "150% (Recommended)"])
    // One given by another app is there to see.
    panel.scale = 1.1
    #expect(panel.scales == [1, 1.1, 1.25, 4.0 / 3, 1.5])
    // Nothing to recommend where there's no choice.
    #expect(Display(name: "Virtual-1", pixelWidth: 1024, pixelHeight: 768).title(ofScale: 1) == "100%")
}

#if canImport(DBus)

@Suite(.enabled(if: PrivateBus.isAvailable, "Needs dbus-daemon"), .serialized)
struct DisplayClientTests {

    /// A window server's screens, the second of which can't be turned.
    private actor Screens {

        var list: [(name: String, model: String, width: Int32, height: Int32, degrees: UInt32, scale: Double)] = [
            ("eDP-1", "BOE 0x0BCA", 2560, 1600, 0, 1.5),
            ("HDMI-A-1", "", 1920, 1080, 90, 1),
        ]

        var arguments: [DBusMessageArgument] {
            let type = DBusSignature.ValueType.struct(.init([.string, .string, .int32, .int32, .uint32, .double, .array(.double), .double])!)
            return [.array(.init(type: type, list.map {
                .struct(.init([
                    .string($0.name), .string($0.model), .int32($0.width), .int32($0.height), .uint32($0.degrees),
                    .double($0.scale), .array(.init(type: .double, [.double(1), .double(1.5)])!), .double(1.5),
                ])!)
            })!)]
        }

        func rotate(_ name: String, _ degrees: UInt32) -> Bool {
            guard name == list[0].name else { return false }
            list[0].degrees = degrees
            return true
        }

        func scale(_ name: String, _ scale: Double) -> Bool {
            guard name == list[0].name, [1, 1.5].contains(scale) else { return false }
            list[0].scale = scale
            return true
        }
    }

    private func withWindowServer(_ body: (DisplayClient, DBusConnection) async throws -> Void) async throws {
        let bus = try await PrivateBus.start()
        defer { bus.stop() }
        let connection = try await DBusConnection.connect(to: bus.address)
        let screens = Screens()
        let signature = DBusSignature(rawValue: "a(ssiiudadd)")!
        await connection.export(DBusExportedObject([
            DBusInterfaceImplementation(
                name: DesktopBus.windowServerInterface,
                methods: [
                    .init(name: DesktopBus.getScreens, outputSignature: signature) { _ in
                        await screens.arguments
                    },
                    .init(name: DesktopBus.rotateScreen, inputSignature: DBusSignature(rawValue: "su")!) { call in
                        guard case let .string(name)? = call.arguments.first, case let .uint32(degrees)? = call.arguments.last,
                              await screens.rotate(name, degrees)
                        else { throw DBusError(name: .failed, message: "It can't be turned") }
                        try await connection.emit(
                            DBusMessage.Signal(
                                path: DesktopBus.windowServerPath,
                                interface: DesktopBus.windowServerInterface,
                                name: DesktopBus.screensChanged
                            ),
                            arguments: await screens.arguments
                        )
                        return []
                    },
                    .init(name: DesktopBus.scaleScreen, inputSignature: DBusSignature(rawValue: "sd")!) { call in
                        guard case let .string(name)? = call.arguments.first, case let .double(scale)? = call.arguments.last,
                              await screens.scale(name, scale)
                        else { throw DBusError(name: .failed, message: "It can't be scaled") }
                        return []
                    },
                ]
            ),
        ]), at: DesktopBus.windowServerPath)
        let client = try await DisplayClient.connect(address: bus.address)
        do {
            try await body(client, connection)
        } catch {
            await client.close()
            await connection.close()
            throw error
        }
        await client.close()
        await connection.close()
    }

    @Test func readsTheScreens() async throws {
        try await withWindowServer { client, server in
            // Not running yet.
            #expect(await client.read() == nil)
            try await server.requestName(DesktopBus.windowServerName)
            #expect(await client.read() == [
                Display(name: "eDP-1", model: "BOE 0x0BCA", pixelWidth: 2560, pixelHeight: 1600, scale: 1.5, scaleChoices: [1, 1.5], automaticScale: 1.5),
                Display(name: "HDMI-A-1", pixelWidth: 1920, pixelHeight: 1080, rotation: .clockwise, scaleChoices: [1, 1.5], automaticScale: 1.5),
            ])
        }
    }

    @Test func turnsAScreenAndHearsIt() async throws {
        try await withWindowServer { client, server in
            try await server.requestName(DesktopBus.windowServerName)
            let changes = await client.changes()
            try await client.rotate("eDP-1", to: .counterclockwise)
            var heard = changes.makeAsyncIterator()
            #expect(await heard.next() != nil)
            #expect(await client.read()?.first?.rotation == .counterclockwise)
        }
    }

    @Test func scalesAScreen() async throws {
        try await withWindowServer { client, server in
            try await server.requestName(DesktopBus.windowServerName)
            try await client.scale("eDP-1", to: 1)
            #expect(await client.read()?.first?.scale == 1)
            await #expect(throws: DBusError.self) {
                try await client.scale("eDP-1", to: 1.1)
            }
        }
    }

    @Test func saysWhenAScreenCannotBeTurned() async throws {
        try await withWindowServer { client, server in
            try await server.requestName(DesktopBus.windowServerName)
            await #expect(throws: DBusError.self) {
                try await client.rotate("HDMI-A-1", to: .half)
            }
        }
    }
}

#endif
