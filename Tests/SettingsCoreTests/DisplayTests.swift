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

@Test func sizesAndRatesToChooseFrom() {
    var monitor = Display(name: "DP-1", pixelWidth: 2560, pixelHeight: 1440, refresh: 59_951, modes: [
        DisplayMode(width: 1920, height: 1080, refresh: 60_000),
        DisplayMode(width: 1920, height: 1080, refresh: 144_000),
        DisplayMode(width: 2560, height: 1440, refresh: 59_951, isPreferred: true),
        DisplayMode(width: 2560, height: 1440, refresh: 59_950),
        DisplayMode(width: 2560, height: 1440, refresh: 144_006),
    ])
    #expect(monitor.resolutions.map(monitor.title(of:)) == ["2560 × 1440 (Recommended)", "1920 × 1080"])
    #expect(monitor.refreshRates.map(\.refreshTitle) == ["144.01 Hz", "59.95 Hz"])
    #expect(monitor.refreshRate?.refresh == 59_951)
    // Another size at its fastest, and back to what suits it.
    #expect(monitor.mode(for: .init(width: 1920, height: 1080))?.refresh == 144_000)
    #expect(monitor.mode(for: .init(width: 2560, height: 1440))?.refresh == 59_951)
    monitor.pixelWidth = 1920
    monitor.pixelHeight = 1080
    #expect(monitor.refreshRates.map(\.refreshTitle) == ["144 Hz", "60 Hz"])
}

@Test func displaysAreUsedAsSomething() {
    var display = Display(name: "DP-1", pixelWidth: 1920, pixelHeight: 1080)
    #expect(display.use == .extended)
    display.isMain = true
    #expect(display.use == .main)
    display.mirrored = "eDP-1"
    #expect(display.use == .mirror("eDP-1"))
    display.isOn = false
    #expect(display.use == .off)
}

@Suite struct DisplayArrangementTests {

    private let left = Display(name: "eDP-1", pixelWidth: 1440, pixelHeight: 900, width: 1440, height: 900)
    private let right = Display(name: "DP-1", pixelWidth: 1920, pixelHeight: 1080, x: 1440, width: 1920, height: 1080)

    private func moving(_ name: String, to x: Double, _ y: Double, in displays: [Display]) -> [Int]? {
        DisplayArrangement.moving(name, to: (x, y), in: displays)?[name].map { [$0.x, $0.y] }
    }

    @Test func goesToTheNearestPlaceBesideAnother() {
        #expect(moving("DP-1", to: -1800, 30, in: [left, right]) == [-1920, 0])
        // Level with the other's bottom, and with its middle.
        #expect(moving("DP-1", to: 1500, -200, in: [left, right]) == [1440, -180])
        #expect(moving("DP-1", to: -300, 1000, in: [left, right]) == [-240, 900])
        // Anywhere else along it, as far as the pointer can still cross.
        #expect(moving("DP-1", to: 700, -1300, in: [left, right]) == [700, -1080])
        #expect(moving("DP-1", to: 9000, -1080, in: [left, right]) == [1440, -968])
        // Back where it was, and alone, there's nothing to do.
        #expect(moving("DP-1", to: 1450, 20, in: [left, right]) == nil)
        #expect(moving("eDP-1", to: 500, 500, in: [left]) == nil)
    }

    @Test func goesOverNoneAndLeavesNoneApart() throws {
        let last = Display(name: "DP-2", pixelWidth: 1920, pixelHeight: 1080, x: 3360, width: 1920, height: 1080)
        let displays = [left, right, last]
        // Where the middle one is isn't free.
        let place = try #require(DisplayArrangement.moving("DP-2", to: (1500, 10), in: displays))
        var moved = last
        (moved.x, moved.y) = try #require(place["DP-2"])
        #expect(!moved.overlaps(left) && !moved.overlaps(right))
        // The middle one can't go from between the others without leaving
        // them apart, so it's only where it still joins them.
        if let place = DisplayArrangement.moving("DP-1", to: (-5000, 0), in: displays) {
            var moved = right
            (moved.x, moved.y) = try #require(place["DP-1"])
            #expect(DisplayArrangement.areTogether([left, moved, last]))
        }
    }

    @Test func leavesOutWhatHasNoPlace() {
        var off = right
        off.isOn = false
        #expect(moving("DP-1", to: 0, 900, in: [left, off]) == nil)
        #expect(moving("eDP-1", to: 0, 900, in: [left, off]) == nil)
    }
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

        /// Whether it's a window server that arranges its screens.
        let isArranged: Bool

        init(isArranged: Bool = false) {
            self.isArranged = isArranged
        }

        var arguments: [DBusMessageArgument] {
            isArranged ? arranged : turned
        }

        private var arranged: [DBusMessageArgument] {
            let mode = DBusSignature.ValueType.struct(.init([.int32, .int32, .uint32, .boolean])!)
            let type = DBusSignature.ValueType.struct(.init([
                .string, .string, .int32, .int32, .uint32, .double, .array(.double), .double,
                .int32, .int32, .int32, .int32, .uint32, .array(mode), .boolean, .boolean, .string, .uint32, .boolean,
            ])!)
            return [.array(.init(type: type, [.struct(.init([
                .string("DP-1"), .string("Dell"), .int32(2560), .int32(1440), .uint32(0), .double(1), .array(.init(type: .double, [.double(1)])!), .double(1),
                .int32(1440), .int32(-20), .int32(2560), .int32(1440), .uint32(59_951),
                .array(.init(type: mode, [.struct(.init([.int32(2560), .int32(1440), .uint32(59_951), .boolean(true)])!)])!),
                .boolean(true), .boolean(false), .string("eDP-1"), .uint32(2), .boolean(true),
            ])!)])!)]
        }

        private var turned: [DBusMessageArgument] {
            let type = DBusSignature.ValueType.struct(.init([.string, .string, .int32, .int32, .uint32, .double, .array(.double), .double])!)
            return [.array(.init(type: type, list.map {
                .struct(.init([
                    .string($0.name), .string($0.model), .int32($0.width), .int32($0.height), .uint32($0.degrees),
                    .double($0.scale), .array(.init(type: .double, [.double(1), .double(1.5)])!), .double(1.5),
                ])!)
            })!)]
        }

        /// What was asked of them, in order.
        private(set) var asked: [String] = []

        func note(_ method: String, _ arguments: [DBusMessageArgument]) {
            asked.append(([method] + arguments.map(Self.words)).joined(separator: " "))
        }

        private static func words(_ argument: DBusMessageArgument) -> String {
            switch argument {
            case let .string(value): value.isEmpty ? "-" : value
            case let .int32(value): "\(value)"
            case let .uint32(value): "\(value)"
            case let .boolean(value): "\(value)"
            case let .array(list): list.map(words).joined(separator: ",")
            case let .struct(fields): Array(fields).map(words).joined(separator: ":")
            default: "?"
            }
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

    private func withWindowServer(_ screens: Screens = Screens(), _ body: (DisplayClient, DBusConnection) async throws -> Void) async throws {
        let bus = try await PrivateBus.start()
        defer { bus.stop() }
        let connection = try await DBusConnection.connect(to: bus.address)
        let signature = DBusSignature(rawValue: screens.isArranged ? "a(ssiiudaddiiiiua(iiub)bbsub)" : "a(ssiiudadd)")!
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
                    .init(name: DesktopBus.setScreenMode, inputSignature: DBusSignature(rawValue: "siiu")!) { call in
                        await screens.note("mode", call.arguments)
                        return []
                    },
                    .init(name: DesktopBus.turnScreen, inputSignature: DBusSignature(rawValue: "sb")!) { call in
                        await screens.note("turn", call.arguments)
                        return []
                    },
                    .init(name: DesktopBus.setPrimaryScreen, inputSignature: DBusSignature(rawValue: "s")!) { call in
                        await screens.note("primary", call.arguments)
                        return []
                    },
                    .init(name: DesktopBus.mirrorScreen, inputSignature: DBusSignature(rawValue: "ss")!) { call in
                        await screens.note("mirror", call.arguments)
                        return []
                    },
                    .init(name: DesktopBus.setScreenVariableRefresh, inputSignature: DBusSignature(rawValue: "sb")!) { call in
                        await screens.note("vary", call.arguments)
                        return []
                    },
                    .init(name: DesktopBus.moveScreens, inputSignature: DBusSignature(rawValue: "a(sii)")!) { call in
                        await screens.note("move", call.arguments)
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

    @Test func readsWhereTheyAreAndWhatTheyShow() async throws {
        try await withWindowServer(Screens(isArranged: true)) { client, server in
            try await server.requestName(DesktopBus.windowServerName)
            #expect(await client.read() == [
                Display(
                    name: "DP-1", model: "Dell", pixelWidth: 2560, pixelHeight: 1440, x: 1440, y: -20, width: 2560, height: 1440,
                    refresh: 59_951, modes: [DisplayMode(width: 2560, height: 1440, refresh: 59_951, isPreferred: true)],
                    mirrored: "eDP-1", variableRefresh: .on, canBeTinted: true, canBeArranged: true
                ),
            ])
        }
    }

    @Test func asksForAnArrangement() async throws {
        let screens = Screens()
        try await withWindowServer(screens) { client, server in
            try await server.requestName(DesktopBus.windowServerName)
            var display = Display(name: "DP-1", pixelWidth: 1920, pixelHeight: 1080)
            try await client.setMode("DP-1", to: DisplayMode(width: 1280, height: 720, refresh: 60_000))
            try await client.move(["DP-1": (-1920, 10)])
            try await client.setVariableRefresh("DP-1", to: true)
            try await client.use(display, as: .main)
            try await client.use(display, as: .mirror("eDP-1"))
            display.mirrored = "eDP-1"
            try await client.use(display, as: .extended)
            try await client.use(display, as: .off)
            display.isOn = false
            try await client.use(display, as: .main)
            #expect(await screens.asked == [
                "mode DP-1 1280 720 60000", "move DP-1:-1920:10", "vary DP-1 true", "primary DP-1", "mirror DP-1 eDP-1",
                "mirror DP-1 -", "turn DP-1 false", "turn DP-1 true", "primary DP-1",
            ])
        }
    }
}

#endif
