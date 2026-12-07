//
//  BluetoothClient.swift
//  CoreApps
//

#if canImport(DBus)
import DBus
#endif

/// The computer's Bluetooth through BlueZ, on the system bus: read,
/// followed and switched, its devices connected, paired and forgotten.
///
/// Pairing may ask something of the user, which BlueZ asks an agent the
/// client serves: `pairingPrompts()` gives what's asked, and `answer`
/// takes what the user said.
///
/// ```swift
/// let client = try await BluetoothClient.connect()
/// let prompts = try await client.pairingPrompts()
/// try await client.pair(device)
/// ```
public final class BluetoothClient: Sendable {

    #if canImport(DBus)

    private let connection: DBusConnection

    private let agent = BluetoothAgent()

    private init(connection: DBusConnection) {
        self.connection = connection
    }

    /// Connects to the system bus, or to the bus at `address`.
    public static func connect(address: String? = nil) async throws -> BluetoothClient {
        BluetoothClient(connection: try await SystemBusConnection.connect(address: address))
    }

    public func close() async {
        await connection.close()
    }

    // MARK: Reading

    /// Bluetooth as it is now. BlueZ isn't started for the question: where
    /// it isn't running there's no Bluetooth to show.
    public func read() async -> BluetoothState {
        guard (try? await connection.nameHasOwner(SystemBus.bluetoothName)) == true,
              let reply = try? await connection.callMethod(
                  destination: SystemBus.bluetoothName,
                  path: SystemBus.bluetoothRootPath,
                  interface: SystemBus.objectManagerInterface,
                  method: DBusMember(rawValue: "GetManagedObjects")!
              )
        else {
            return BluetoothState()
        }
        return Self.state(objects: Self.objects(reply.first))
    }

    /// Something each time BlueZ says anything changed, or a device comes
    /// or goes: when to read again.
    public func changes() async -> AsyncStream<Void> {
        await SystemBusConnection.changes(on: connection, matching: [
            SystemBusConnection.under(SystemBus.bluetoothPath),
            .signal(interface: SystemBus.objectManagerInterface, path: SystemBus.bluetoothRootPath),
        ])
    }

    // MARK: Changing

    /// Turns an adapter on or off.
    public func setPowered(_ isPowered: Bool, adapter: String) async throws {
        try await connection.setProperty(
            destination: SystemBus.bluetoothName,
            path: try Self.path(adapter),
            interface: SystemBus.bluetoothAdapterInterface,
            name: "Powered",
            value: .boolean(isPowered)
        )
    }

    /// Has an adapter look for devices, or stop. BlueZ stops by itself
    /// when the client's connection closes.
    public func setDiscovering(_ isDiscovering: Bool, adapter: String) async throws {
        try await connection.callMethod(
            destination: SystemBus.bluetoothName,
            path: try Self.path(adapter),
            interface: SystemBus.bluetoothAdapterInterface,
            method: DBusMember(rawValue: isDiscovering ? "StartDiscovery" : "StopDiscovery")!
        )
    }

    /// Connects a paired device, or lets it go. Connecting takes as long
    /// as the device does to answer, or to be given up on.
    public func setConnected(_ isConnected: Bool, device: String) async throws {
        try await connection.callMethod(
            destination: SystemBus.bluetoothName,
            path: try Self.path(device),
            interface: SystemBus.bluetoothDeviceInterface,
            method: DBusMember(rawValue: isConnected ? "Connect" : "Disconnect")!,
            timeout: .seconds(45)
        )
    }

    /// Pairs with a device, trusts it so it may connect by itself from
    /// then on, and connects it. What pairing asks comes through
    /// `pairingPrompts()`, so start that first.
    ///
    /// - Throws: BlueZ's error when the pairing fails or is refused. A
    ///   device that pairs and then doesn't connect has still paired.
    public func pair(_ device: String) async throws {
        let path = try Self.path(device)
        defer {
            Task { await agent.dismiss() }
        }
        try await connection.callMethod(
            destination: SystemBus.bluetoothName,
            path: path,
            interface: SystemBus.bluetoothDeviceInterface,
            method: DBusMember(rawValue: "Pair")!,
            // As long as someone takes to read six digits and find a key.
            timeout: .seconds(120)
        )
        try? await connection.setProperty(
            destination: SystemBus.bluetoothName,
            path: path,
            interface: SystemBus.bluetoothDeviceInterface,
            name: "Trusted",
            value: .boolean(true)
        )
        _ = try? await connection.callMethod(
            destination: SystemBus.bluetoothName,
            path: path,
            interface: SystemBus.bluetoothDeviceInterface,
            method: DBusMember(rawValue: "Connect")!,
            timeout: .seconds(45)
        )
    }

    /// Stops a pairing that's under way.
    public func cancelPairing(_ device: String) async {
        await agent.dismiss()
        guard let path = try? Self.path(device) else { return }
        _ = try? await connection.callMethod(
            destination: SystemBus.bluetoothName,
            path: path,
            interface: SystemBus.bluetoothDeviceInterface,
            method: DBusMember(rawValue: "CancelPairing")!
        )
    }

    /// Forgets a device: it's no longer paired, and would have to pair
    /// again.
    public func forget(_ device: String, adapter: String) async throws {
        try await connection.callMethod(
            destination: SystemBus.bluetoothName,
            path: try Self.path(adapter),
            interface: SystemBus.bluetoothAdapterInterface,
            method: DBusMember(rawValue: "RemoveDevice")!,
            arguments: [.objectPath(try Self.path(device))]
        )
    }

    // MARK: Pairing

    /// Serves the pairing agent and registers it with BlueZ, which then
    /// asks it what this client's pairings need. Gives each thing asked,
    /// and `nil` when what was asked no longer is.
    ///
    /// - Throws: BlueZ's error when it won't take the agent.
    public func pairingPrompts() async throws -> AsyncStream<BluetoothPairingPrompt?> {
        await connection.export(DBusExportedObject([agent.implementation()]), at: SystemBus.bluetoothAgentPath)
        do {
            try await connection.callMethod(
                destination: SystemBus.bluetoothName,
                path: SystemBus.bluetoothPath,
                interface: SystemBus.bluetoothAgentManagerInterface,
                method: DBusMember(rawValue: "RegisterAgent")!,
                // It can show a code and take one.
                arguments: [.objectPath(SystemBus.bluetoothAgentPath), .string("KeyboardDisplay")]
            )
        } catch {
            await connection.unexport(at: SystemBus.bluetoothAgentPath)
            throw error
        }
        return agent.prompts
    }

    /// Answers a prompt. Does nothing for one that's over.
    public func answer(_ prompt: BluetoothPairingPrompt, _ answer: BluetoothPairingAnswer) async {
        await agent.answer(prompt.id, answer)
    }

    // MARK: Arguments

    private static func path(_ path: String) throws -> DBusObjectPath {
        guard let path = DBusObjectPath(rawValue: path) else {
            throw DBusProtocolError.invalidValue("Not an object path: \(path)")
        }
        return path
    }

    /// What one of BlueZ's objects has: interfaces to properties.
    typealias Interfaces = [String: [String: DBusMessageArgument]]

    /// Bluetooth from BlueZ's objects, as its object manager lists them.
    static func state(objects: [DBusObjectPath: Interfaces]) -> BluetoothState {
        let adapterInterface = SystemBus.bluetoothAdapterInterface.rawValue
        let adapter = objects
            .filter { $0.value[adapterInterface] != nil }
            .keys
            .min { $0.rawValue < $1.rawValue }
        var state = BluetoothState(adapter: adapter?.rawValue)
        guard let adapter, let properties = objects[adapter]?[adapterInterface] else {
            return state
        }
        func flag(_ properties: [String: DBusMessageArgument], _ key: String) -> Bool {
            if case let .boolean(value)? = properties[key] { return value }
            return false
        }
        state.isPowered = flag(properties, "Powered")
        state.isDiscovering = flag(properties, "Discovering")
        state.name = properties["Alias"]?.stringValue ?? properties["Name"]?.stringValue ?? ""
        for (path, interfaces) in objects {
            guard let properties = interfaces[SystemBus.bluetoothDeviceInterface.rawValue] else { continue }
            // Another adapter's devices aren't this one's to show.
            if case let .objectPath(owner)? = properties["Adapter"], owner != adapter {
                continue
            }
            let address = properties["Address"]?.stringValue ?? ""
            var name = properties["Alias"]?.stringValue ?? properties["Name"]?.stringValue ?? ""
            // BlueZ makes an alias of the address for a device with no
            // name: `00-11-22-33-44-55`.
            if name.replacing("-", with: ":") == address {
                name = ""
            }
            var device = BluetoothDevice(
                path: path.rawValue,
                name: name,
                address: address,
                isPaired: flag(properties, "Paired"),
                isConnected: flag(properties, "Connected"),
                icon: properties["Icon"]?.stringValue ?? ""
            )
            if case let .byte(percentage)? = interfaces[SystemBus.bluetoothBatteryInterface.rawValue]?["Percentage"] {
                device.battery = min(percentage, 100)
            }
            if case let .int16(signal)? = properties["RSSI"] {
                device.signal = signal
            }
            state.devices.append(device)
        }
        state.devices.sort { $0.path < $1.path }
        return state
    }

    /// `GetManagedObjects`'s reply as objects: `a{oa{sa{sv}}}`.
    static func objects(_ argument: DBusMessageArgument?) -> [DBusObjectPath: Interfaces] {
        guard case let .dictionary(paths)? = argument else { return [:] }
        var objects: [DBusObjectPath: Interfaces] = [:]
        for entry in paths {
            guard case let .objectPath(path) = entry.key, case let .dictionary(interfaces) = entry.value else { continue }
            var found = Interfaces()
            for interface in interfaces {
                guard let name = interface.key.stringValue, case let .dictionary(properties) = interface.value else { continue }
                var values: [String: DBusMessageArgument] = [:]
                for property in properties {
                    guard let key = property.key.stringValue else { continue }
                    if case let .variant(variant) = property.value {
                        values[key] = variant.element
                    } else {
                        values[key] = property.value
                    }
                }
                found[name] = values
            }
            objects[path] = found
        }
        return objects
    }

    #else

    /// This platform has no D-Bus, so there's no BlueZ to ask.
    public static func connect(address: String? = nil) async throws -> BluetoothClient {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func close() async { }

    public func read() async -> BluetoothState {
        BluetoothState()
    }

    public func changes() async -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }

    public func setPowered(_ isPowered: Bool, adapter: String) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func setDiscovering(_ isDiscovering: Bool, adapter: String) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func setConnected(_ isConnected: Bool, device: String) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func pair(_ device: String) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func cancelPairing(_ device: String) async { }

    public func forget(_ device: String, adapter: String) async throws {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func pairingPrompts() async throws -> AsyncStream<BluetoothPairingPrompt?> {
        throw DesktopSettingsClient.Failure.noBus
    }

    public func answer(_ prompt: BluetoothPairingPrompt, _ answer: BluetoothPairingAnswer) async { }

    #endif
}

#if canImport(DBus)

/// BlueZ's pairing agent, `org.bluez.Agent1`: what BlueZ asks while a
/// device pairs. It keeps no UI: `prompts` says what to ask, and `answer`
/// what was said, which answers BlueZ's call.
actor BluetoothAgent {

    nonisolated let prompts: AsyncStream<BluetoothPairingPrompt?>

    private let continuation: AsyncStream<BluetoothPairingPrompt?>.Continuation

    private var lastID = 0

    /// The question BlueZ waits to hear about.
    private var waiting: (id: Int, reply: CheckedContinuation<BluetoothPairingAnswer, Never>)?

    init() {
        (prompts, continuation) = AsyncStream.makeStream(of: BluetoothPairingPrompt?.self)
    }

    // MARK: From the UI

    func answer(_ id: Int, _ answer: BluetoothPairingAnswer) {
        guard let waiting, waiting.id == id else { return }
        self.waiting = nil
        waiting.reply.resume(returning: answer)
        continuation.yield(nil)
    }

    /// Takes back whatever is asked or shown: the pairing is over, or
    /// BlueZ cancelled.
    func dismiss() {
        if let waiting {
            self.waiting = nil
            waiting.reply.resume(returning: .reject)
        }
        continuation.yield(nil)
    }

    // MARK: From BlueZ

    /// Asks something, and waits for the answer. A question still open is
    /// refused: BlueZ asks one thing at a time.
    private func ask(_ arguments: [DBusMessageArgument], _ kind: BluetoothPairingPrompt.Kind) async -> BluetoothPairingAnswer {
        if let waiting {
            self.waiting = nil
            waiting.reply.resume(returning: .reject)
        }
        lastID += 1
        let prompt = BluetoothPairingPrompt(id: lastID, device: Self.device(arguments), kind: kind)
        return await withCheckedContinuation { reply in
            waiting = (prompt.id, reply)
            continuation.yield(prompt)
        }
    }

    /// Shows something with no answer, until it's dismissed.
    private func show(_ arguments: [DBusMessageArgument], _ kind: BluetoothPairingPrompt.Kind) {
        lastID += 1
        continuation.yield(BluetoothPairingPrompt(id: lastID, device: Self.device(arguments), kind: kind))
    }

    private static func device(_ arguments: [DBusMessageArgument]) -> String {
        if case let .objectPath(path)? = arguments.first {
            return path.rawValue
        }
        return ""
    }

    static let rejected = DBusError.Name(rawValue: "org.bluez.Error.Rejected")!

    private static func refuse() -> DBusError {
        DBusError(name: rejected, message: "The pairing was refused")
    }

    nonisolated func implementation() -> DBusInterfaceImplementation {
        func method(
            _ name: String,
            _ input: String,
            _ output: String = "",
            _ handler: @escaping @Sendable (BluetoothAgent, [DBusMessageArgument]) async throws -> [DBusMessageArgument]
        ) -> DBusInterfaceImplementation.Method {
            .init(
                name: DBusMember(rawValue: name)!,
                inputSignature: DBusSignature(rawValue: input)!,
                outputSignature: DBusSignature(rawValue: output)!
            ) { [weak self] call in
                guard let self else { throw Self.refuse() }
                return try await handler(self, call.arguments)
            }
        }
        return DBusInterfaceImplementation(
            name: SystemBus.bluetoothAgentInterface,
            methods: [
                method("Release", "") { agent, _ in
                    await agent.dismiss()
                    return []
                },
                method("RequestPinCode", "o", "s") { agent, arguments in
                    guard case let .text(pin) = await agent.ask(arguments, .enterPIN), !pin.isEmpty else {
                        throw Self.refuse()
                    }
                    return [.string(pin)]
                },
                method("DisplayPinCode", "os") { agent, arguments in
                    await agent.show(arguments, .display(code: arguments.dropFirst().first?.stringValue ?? ""))
                    return []
                },
                method("RequestPasskey", "o", "u") { agent, arguments in
                    guard case let .text(text) = await agent.ask(arguments, .enterPasskey),
                          let passkey = BluetoothPairingPrompt.passkey(text)
                    else {
                        throw Self.refuse()
                    }
                    return [.uint32(passkey)]
                },
                method("DisplayPasskey", "ouq") { agent, arguments in
                    guard arguments.count > 1, case let .uint32(passkey) = arguments[1] else { return [] }
                    await agent.show(arguments, .display(code: BluetoothPairingPrompt.code(passkey: passkey)))
                    return []
                },
                method("RequestConfirmation", "ou") { agent, arguments in
                    guard arguments.count > 1, case let .uint32(passkey) = arguments[1],
                          await agent.ask(arguments, .confirm(code: BluetoothPairingPrompt.code(passkey: passkey))) == .accept
                    else {
                        throw Self.refuse()
                    }
                    return []
                },
                method("RequestAuthorization", "o") { agent, arguments in
                    guard await agent.ask(arguments, .authorize) == .accept else {
                        throw Self.refuse()
                    }
                    return []
                },
                // A device this client just paired may use what it offers.
                method("AuthorizeService", "os") { _, _ in [] },
                method("Cancel", "") { agent, _ in
                    await agent.dismiss()
                    return []
                },
            ]
        )
    }
}

#endif
