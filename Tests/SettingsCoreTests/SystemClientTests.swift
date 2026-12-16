//
//  SystemClientTests.swift
//  CoreApps
//
//  The system bus's clients: what they make of the services' replies, and
//  Bluetooth pairing on a bus of the tests' own, with a stand-in BlueZ
//  that asks the client's agent as BlueZ does.
//

#if canImport(DBus)

import DBus
import Foundation
import Testing
@testable import SettingsCore

// MARK: - Arguments

private func variants(_ values: [(String, DBusMessageArgument)]) -> DBusMessageArgument.Dictionary {
    DBusMessageArgument.Dictionary(keyType: .string, valueType: .variant, values.map {
        .init(key: .string($0.0), value: .variant(.init($0.1)))
    })!
}

private func bytes(_ text: String) -> DBusMessageArgument {
    .array(DBusMessageArgument.Array(type: .byte, text.utf8.map { .byte($0) })!)
}

private let propertiesType = DBusSignature.DictionaryType(key: .string, value: .variant)!

/// `a{oa{sa{sv}}}`, as an object manager lists its objects.
private func managedObjects(_ objects: [(String, [(String, [(String, DBusMessageArgument)])])]) -> DBusMessageArgument {
    let interfacesType = DBusSignature.DictionaryType(key: .string, value: .dictionary(propertiesType))!
    let entries = objects.map { path, interfaces in
        DBusMessageArgument.Dictionary.Entry(
            key: .objectPath(DBusObjectPath(rawValue: path)!),
            value: .dictionary(DBusMessageArgument.Dictionary(
                keyType: .string,
                valueType: .dictionary(propertiesType),
                interfaces.map { .init(key: .string($0.0), value: .dictionary(variants($0.1))) }
            )!)
        )
    }
    return .dictionary(DBusMessageArgument.Dictionary(keyType: .objectPath, valueType: .dictionary(interfacesType), entries)!)
}

private let adapterPath = "/org/bluez/hci0"

private func device(_ number: Int) -> String {
    "\(adapterPath)/dev_\(number)"
}

private let bluetoothObjects = managedObjects([
    (adapterPath, [("org.bluez.Adapter1", [
        ("Powered", .boolean(true)), ("Discovering", .boolean(true)), ("Alias", .string("computer")),
    ])]),
    (device(1), [
        ("org.bluez.Device1", [
            ("Alias", .string("Headphones")), ("Address", .string("00:11:22:33:44:51")),
            ("Paired", .boolean(true)), ("Connected", .boolean(true)), ("Icon", .string("audio-headset")),
            ("Adapter", .objectPath(DBusObjectPath(rawValue: adapterPath)!)),
        ]),
        ("org.bluez.Battery1", [("Percentage", .byte(80))]),
    ]),
    (device(2), [("org.bluez.Device1", [
        ("Alias", .string("Keyboard")), ("Address", .string("00:11:22:33:44:52")),
        ("Paired", .boolean(false)), ("Connected", .boolean(false)), ("RSSI", .int16(-48)),
    ])]),
    // No name of its own: BlueZ makes an alias of its address.
    (device(3), [("org.bluez.Device1", [
        ("Alias", .string("00-11-22-33-44-53")), ("Address", .string("00:11:22:33:44:53")),
        ("Paired", .boolean(false)),
    ])]),
    // Another adapter's.
    ("/org/bluez/hci1/dev_9", [("org.bluez.Device1", [
        ("Alias", .string("Elsewhere")), ("Paired", .boolean(true)),
        ("Adapter", .objectPath(DBusObjectPath(rawValue: "/org/bluez/hci1")!)),
    ])]),
    ("/org/bluez/hci1", [("org.bluez.Adapter1", [("Powered", .boolean(false))])]),
])

@Test func readsBluetoothFromItsObjects() {
    let state = BluetoothClient.state(objects: BluetoothClient.objects(bluetoothObjects))
    #expect(state.hasService)
    #expect(state.adapter == adapterPath)
    #expect(state.name == "computer")
    #expect(state.isPowered)
    #expect(state.isDiscovering)
    #expect(state.devices.count == 3)
    #expect(state.paired == [BluetoothDevice(
        path: device(1), name: "Headphones", address: "00:11:22:33:44:51",
        isPaired: true, isConnected: true, icon: "audio-headset", battery: 80
    )])
    #expect(state.nearby.map(\.name) == ["Keyboard"])
    #expect(state.nearby.first?.signal == -48)
    #expect(state.devices.last?.name == "")

    let none = BluetoothClient.state(objects: [:])
    #expect(none.hasService)
    #expect(none.adapter == nil)
    #expect(BluetoothClient.objects(.string("no")).isEmpty)
}

@Test func readsHowWornABatteryIs() {
    let battery: [String: DBusMessageArgument] = [
        "Type": .uint32(2), "PowerSupply": .boolean(true), "Capacity": .double(87.4), "ChargeCycles": .int32(212),
    ]
    #expect(PowerClient.health(of: battery) == BatteryHealth(capacity: 87.4, cycles: 212))
    // UPower says -1 when the battery doesn't count, and 0 when it doesn't
    // say what it holds.
    #expect(PowerClient.health(of: battery.merging(["ChargeCycles": .int32(-1)]) { $1 })?.cycles == nil)
    #expect(PowerClient.health(of: battery.merging(["Capacity": .double(0)]) { $1 }) == nil)
    // A mouse's battery isn't the computer's.
    #expect(PowerClient.health(of: battery.merging(["PowerSupply": .boolean(false)]) { $1 }) == nil)
    #expect(PowerClient.limit(of: battery, at: "/b") == nil)
}

@Test func readsPowerFromItsServices() {
    func profile(_ name: String) -> DBusMessageArgument {
        .dictionary(variants([("Profile", .string(name)), ("Driver", .string("placeholder"))]))
    }
    let profiles: [String: DBusMessageArgument] = [
        "ActiveProfile": .string("balanced"),
        "PerformanceDegraded": .string(""),
        "Profiles": .array(DBusMessageArgument.Array(
            type: .dictionary(propertiesType),
            [profile("power-saver"), profile("balanced"), profile("something-new")]
        )!),
    ]
    let battery: [String: DBusMessageArgument] = [
        "IsPresent": .boolean(true), "Type": .uint32(2), "Percentage": .double(64.5),
        "State": .uint32(2), "TimeToEmpty": .int64(5400), "TimeToFull": .int64(0),
    ]
    let state = PowerClient.state(battery: battery, profiles: profiles)
    #expect(state.modes == [.powerSaver, .balanced])
    #expect(state.activeMode == .balanced)
    #expect(state.battery == Battery(percentage: 64.5, charge: .discharging, secondsToEmpty: 5400))

    // A desktop computer's display device isn't a battery.
    let desktop = PowerClient.state(battery: ["IsPresent": .boolean(false), "Type": .uint32(0)], profiles: [:])
    #expect(desktop.battery == nil)
    #expect(desktop.modes.isEmpty)
    #expect(desktop.activeMode == nil)
}

@Test func readsAndWritesWiFiConnections() throws {
    let accessPoint = WiFiClient.accessPoint(
        path: DBusObjectPath(rawValue: "/ap/1")!,
        device: DBusObjectPath(rawValue: "/d/1")!,
        properties: [
            "Ssid": bytes("Café"), "Strength": .byte(71), "Flags": .uint32(1),
            "WpaFlags": .uint32(0), "RsnFlags": .uint32(0x188),
        ],
        isActive: true
    )
    #expect(accessPoint == WiFiState.AccessPoint(
        path: "/ap/1", device: "/d/1", ssid: "Café", strength: 71, flags: 1, rsnFlags: 0x188, isActive: true
    ))

    let groupType = DBusSignature.DictionaryType(key: .string, value: .variant)!
    func settings(_ groups: [(String, [(String, DBusMessageArgument)])]) -> DBusMessageArgument {
        .dictionary(DBusMessageArgument.Dictionary(
            keyType: .string,
            valueType: .dictionary(groupType),
            groups.map { .init(key: .string($0.0), value: .dictionary(variants($0.1))) }
        )!)
    }
    #expect(WiFiClient.savedSSID(settings([
        ("connection", [("id", .string("Home"))]),
        ("802-11-wireless", [("ssid", bytes("Home"))]),
    ])) == "Home")
    #expect(WiFiClient.savedSSID(settings([("connection", [("id", .string("Wired"))])])) == nil)

    // A new connection says only the password and its kind.
    let home = WiFiNetwork(ssid: "Home", strength: 80, security: .password)
    #expect(try WiFiClient.newConnection(for: home, password: "a password") == settings([
        ("802-11-wireless-security", [("key-mgmt", .string("wpa-psk")), ("psk", .string("a password"))]),
    ]))
    let newer = WiFiNetwork(ssid: "Newer", strength: 80, security: .sae)
    #expect(try WiFiClient.newConnection(for: newer, password: "a password") == settings([
        ("802-11-wireless-security", [("key-mgmt", .string("sae")), ("psk", .string("a password"))]),
    ]))
    let cafe = WiFiNetwork(ssid: "Cafe", strength: 80, security: .open)
    #expect(try WiFiClient.newConnection(for: cafe, password: nil) == settings([]))
}

// MARK: - Pairing

/// What the stand-in BlueZ was asked.
private actor Asked {

    var agent: (name: DBusBusName, path: DBusObjectPath)?

    var calls: [String] = []

    func register(_ name: DBusBusName, _ path: DBusObjectPath) {
        agent = (name, path)
    }

    func note(_ call: String) {
        calls.append(call)
    }
}

@Suite(.enabled(if: PrivateBus.isAvailable, "Needs dbus-daemon"), .serialized)
struct BluetoothPairingTests {

    @Test func pairsWhenTheCodeIsConfirmed() async throws {
        try await withBlueZ(asking: "RequestConfirmation", [.uint32(4321)]) { client, asked in
            let prompts = try await client.pairingPrompts()
            #expect(await asked.agent?.path == SystemBus.bluetoothAgentPath)
            async let paired: Void = client.pair(device(2))
            let prompt = try #require(await first(prompts) ?? nil)
            #expect(prompt.device == device(2))
            #expect(prompt.kind == .confirm(code: "004321"))
            await client.answer(prompt, .accept)
            try await paired
            // Paired, then trusted and connected.
            #expect(await asked.calls == ["Pair", "Set Trusted", "Connect"])
        }
    }

    @Test func doesNotPairWhenTheCodeIsRefused() async throws {
        try await withBlueZ(asking: "RequestConfirmation", [.uint32(123456)]) { client, asked in
            let prompts = try await client.pairingPrompts()
            async let paired: Void = client.pair(device(2))
            let prompt = try #require(await first(prompts) ?? nil)
            #expect(prompt.kind == .confirm(code: "123456"))
            await client.answer(prompt, .reject)
            var failure: (any Error)?
            do {
                try await paired
            } catch {
                failure = error
            }
            #expect(failure is DBusError)
            #expect(await asked.calls == ["Pair"])
        }
    }

    @Test func givesThePasskeyTyped() async throws {
        try await withBlueZ(asking: "RequestPasskey", [], expecting: .uint32(42)) { client, asked in
            let prompts = try await client.pairingPrompts()
            async let paired: Void = client.pair(device(2))
            let prompt = try #require(await first(prompts) ?? nil)
            #expect(prompt.kind == .enterPasskey)
            await client.answer(prompt, .text("000042"))
            try await paired
            #expect(await asked.calls.first == "Pair")
        }
    }

    @Test func givesThePINTyped() async throws {
        try await withBlueZ(asking: "RequestPinCode", [], expecting: .string("0000")) { client, _ in
            let prompts = try await client.pairingPrompts()
            async let paired: Void = client.pair(device(2))
            let prompt = try #require(await first(prompts) ?? nil)
            #expect(prompt.kind == .enterPIN)
            await client.answer(prompt, .text("0000"))
            try await paired
        }
    }

    @Test func showsACodeToTypeOnTheDevice() async throws {
        try await withBlueZ(asking: "DisplayPasskey", [.uint32(987654), .uint16(0)]) { client, _ in
            let prompts = try await client.pairingPrompts()
            try await client.pair(device(2))
            var seen: [BluetoothPairingPrompt?] = []
            for _ in 0 ..< 2 {
                seen.append(await first(prompts) ?? nil)
            }
            // Shown, then taken back once the pairing is over.
            #expect(seen.first??.kind == .display(code: "987654"))
            #expect(seen.last == .some(nil))
        }
    }

    @Test func readsAndForgets() async throws {
        try await withBlueZ(asking: "RequestConfirmation", [.uint32(1)]) { client, asked in
            let state = await client.read()
            #expect(state.adapter == adapterPath)
            #expect(state.paired.map(\.name) == ["Headphones"])
            try await client.forget(device(1), adapter: adapterPath)
            try await client.setDiscovering(true, adapter: adapterPath)
            try await client.setConnected(false, device: device(2))
            #expect(await asked.calls == ["RemoveDevice \(device(1))", "StartDiscovery", "Disconnect"])
        }
    }

    @Test func readsNothingWithoutBlueZ() async throws {
        let bus = try await PrivateBus.start()
        defer { bus.stop() }
        let client = try await BluetoothClient.connect(address: bus.address)
        #expect(await client.read() == BluetoothState())
        await #expect(throws: DBusError.self) {
            _ = try await client.pairingPrompts()
        }
        await client.close()
    }

    // MARK: The stand-in

    /// Runs a stand-in BlueZ whose `Pair` asks the caller's agent one
    /// thing, and pairs when the agent's answer is the one expected.
    private func withBlueZ(
        asking question: String,
        _ arguments: [DBusMessageArgument],
        expecting answer: DBusMessageArgument? = nil,
        _ body: (BluetoothClient, Asked) async throws -> Void
    ) async throws {
        let bus = try await PrivateBus.start()
        defer { bus.stop() }
        let connection = try await DBusConnection.connect(to: bus.address)
        let asked = Asked()

        func method(
            _ name: String,
            _ input: String = "",
            _ output: String = "",
            _ handler: @escaping @Sendable (DBusMethodCall) async throws -> [DBusMessageArgument]
        ) -> DBusInterfaceImplementation.Method {
            .init(
                name: DBusMember(rawValue: name)!,
                inputSignature: DBusSignature(rawValue: input)!,
                outputSignature: DBusSignature(rawValue: output)!,
                handler: handler
            )
        }
        func noting(_ name: String, _ input: String = "") -> DBusInterfaceImplementation.Method {
            method(name, input) { call in
                if case let .objectPath(path)? = call.arguments.first {
                    await asked.note("\(name) \(path.rawValue)")
                } else {
                    await asked.note(name)
                }
                return []
            }
        }

        await connection.export(DBusExportedObject([DBusInterfaceImplementation(
            name: SystemBus.objectManagerInterface,
            methods: [method("GetManagedObjects", "", "a{oa{sa{sv}}}") { _ in [bluetoothObjects] }]
        )]), at: SystemBus.bluetoothRootPath)
        await connection.export(DBusExportedObject([DBusInterfaceImplementation(
            name: SystemBus.bluetoothAgentManagerInterface,
            methods: [method("RegisterAgent", "os") { call in
                guard let sender = call.sender, case let .objectPath(path)? = call.arguments.first else {
                    throw DBusError(name: .invalidArguments, message: "RegisterAgent takes a path")
                }
                await asked.register(sender, path)
                return []
            }]
        )]), at: SystemBus.bluetoothPath)
        await connection.export(DBusExportedObject([DBusInterfaceImplementation(
            name: SystemBus.bluetoothAdapterInterface,
            methods: [noting("RemoveDevice", "o"), noting("StartDiscovery"), noting("StopDiscovery")]
        )]), at: DBusObjectPath(rawValue: adapterPath)!)
        let devicePath = DBusObjectPath(rawValue: device(2))!
        await connection.export(DBusExportedObject([
            DBusInterfaceImplementation(
                name: SystemBus.bluetoothDeviceInterface,
                methods: [
                    method("Pair") { [connection] _ in
                        await asked.note("Pair")
                        guard let agent = await asked.agent else {
                            throw DBusError(name: DBusError.Name(rawValue: "org.bluez.Error.AuthenticationFailed")!, message: "No agent")
                        }
                        // The agent's refusal is the pairing's failure.
                        let reply = try await connection.callMethod(
                            destination: agent.name,
                            path: agent.path,
                            interface: SystemBus.bluetoothAgentInterface,
                            method: DBusMember(rawValue: question)!,
                            arguments: [.objectPath(devicePath)] + arguments
                        )
                        if let answer, reply.first != answer {
                            throw DBusError(name: DBusError.Name(rawValue: "org.bluez.Error.AuthenticationFailed")!, message: "Wrong code")
                        }
                        return []
                    },
                    noting("Connect"),
                    noting("Disconnect"),
                    noting("CancelPairing"),
                ],
                // The one property the client sets.
                properties: [.init(name: "Trusted", type: .boolean, access: .readwrite, get: { .boolean(false) }, set: { _ in
                    await asked.note("Set Trusted")
                })]
            ),
        ]), at: devicePath)
        try await connection.requestName(SystemBus.bluetoothName)

        let client = try await BluetoothClient.connect(address: bus.address)
        do {
            try await body(client, asked)
        } catch {
            await client.close()
            await connection.close()
            throw error
        }
        await client.close()
        await connection.close()
    }
}

#endif
