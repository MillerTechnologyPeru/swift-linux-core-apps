//
//  InputSettingsTests.swift
//  CoreApps
//

import Foundation
import Testing
@testable import SettingsCore

#if canImport(DBus)
import DBus
#endif

// MARK: - Settings

@Suite struct InputSettingsTests {

    @Test func readsWhatThePortalServes() {
        let appearance = DesktopAppearance(values: [
            "org.gnome.desktop.peripherals.mouse": ["speed": .double(0.5), "accel-profile": .string("flat")],
            "org.gnome.desktop.peripherals.touchpad": ["speed": .double(-1), "click-method": .string("areas"), "send-events": .string("disabled-on-external-mouse")],
            "org.gnome.desktop.input-sources": [
                "sources": .stringPairs([.init("xkb", "us"), .init("ibus", "anthy")]),
                "xkb-options": .strings(["compose:ralt"]),
            ],
        ])
        #expect(appearance.values[.mouseSpeed] == 0.5)
        #expect(appearance.values[.touchpadSpeed] == -1)
        #expect(appearance.values[.mouseAcceleration] == .off)
        #expect(appearance.values[.secondaryClick] == .areas)
        #expect(appearance.values[.touchpadUse] == .withoutMouse)
        #expect(appearance.values[.inputSources] == [InputSource(name: "us"), InputSource(kind: "ibus", name: "anthy")])
        #expect(appearance.values[.keyboardOptions]?[group: "compose"] == "ralt")
        // Not served, so not known.
        #expect(appearance.values[.tapToClick] == nil)
        #expect(appearance.values.has(DesktopValues.mouseNamespace))
        #expect(!appearance.values.has(DesktopValues.keyboardNamespace))
    }

    @Test func followsChanges() {
        var appearance = DesktopAppearance()
        let touchpad = DesktopValues.touchpadNamespace
        let isNew = appearance.apply(namespace: touchpad, key: "tap-to-click", value: .bool(true))
        let isNewAgain = appearance.apply(namespace: touchpad, key: "tap-to-click", value: .bool(true))
        let isOther = appearance.apply(namespace: "org.gnome.desktop.a11y", key: "theme", value: .string("x"))
        #expect(isNew)
        #expect(!isNewAgain)
        #expect(!isOther)
        #expect(appearance.values[.tapToClick] == true)
        // A value of another type, or one that isn't known, isn't one.
        appearance.apply(namespace: touchpad, key: "tap-to-click", value: .string("yes"))
        appearance.apply(namespace: touchpad, key: "click-method", value: .string("shout"))
        #expect(appearance.values[.tapToClick] == nil)
        #expect(appearance.values[.secondaryClick] == nil)
    }

    @Test func anOptionReplacesItsGroups() {
        var options = XKBOptions(["compose:ralt", "caps:escape", "compose:menu"])
        #expect(options[group: "compose"] == "menu")
        options[group: "compose"] = "rctrl"
        #expect(options.options == ["caps:escape", "compose:rctrl"])
        options[group: "compose"] = nil
        #expect(options.options == ["caps:escape"])
        #expect(options[group: "lv3"] == nil)
    }
}

// MARK: - Shortcuts

@Suite struct KeyboardShortcutTests {

    @Test func keysInWords() {
        #expect(ShortcutKeys("<Shift><Super>q").title == "Shift-Super-Q")
        #expect(ShortcutKeys("<Control>space").title == "Control-Space")
        #expect(ShortcutKeys("F11").title == "F11")
        #expect(ShortcutKeys("XF86Tools").title == "Tools")
    }

    @Test func findsWhatHasTheKeys() {
        var input = DesktopValues()
        input[.shortcut(.showApps)] = [ShortcutKeys("<Super>space")]
        input[.customShortcuts] = [CustomShortcut(name: "Terminal", command: "foot", keys: ShortcutKeys("<Super>t"))]
        #expect(input.owner(of: ShortcutKeys("<Super>space")) == .action(.showApps))
        #expect(input.owner(of: ShortcutKeys("<Super>t")) == .custom(0, name: "Terminal"))
        #expect(input.owner(of: ShortcutKeys("<Super>x")) == nil)
    }

    @Test func everyActionIsListedOnce() {
        let listed = ShortcutAction.groups.flatMap(\.actions)
        #expect(listed.count == ShortcutAction.allCases.count)
        #expect(Set(listed) == Set(ShortcutAction.allCases))
    }
}

// MARK: - Layouts

@Suite struct KeyboardLayoutCatalogTests {

    private let catalog = KeyboardLayoutCatalog(list: """
        ! model
          pc105           Generic 105-key PC

        ! layout
          us              English (US)
          de              German
          custom          A user-defined custom Layout

        ! variant
          nodeadkeys      de: German (no dead keys)
          dvorak          us: English (Dvorak)

        ! option
          compose              Position of Compose key
        """)

    @Test func readsXKBsList() {
        #expect(catalog.layouts.map(\.id) == ["us+dvorak", "us", "de", "de+nodeadkeys"])
        #expect(catalog.title(of: InputSource(name: "de+nodeadkeys")) == "German (no dead keys)")
        #expect(catalog.title(of: InputSource(name: "xx")) == "xx")
    }

    @Test func findsLayouts() {
        #expect(catalog.matching("german DEAD").map(\.id) == ["de+nodeadkeys"])
        #expect(catalog.matching(" ").count == 4)
        #expect(catalog.matching("klingon").isEmpty)
    }

    @Test func theSessionsLayoutWhenNoneIsChosen() {
        #expect(KeyboardLayoutCatalog.sessionSources(environment: [:]) == [InputSource(name: "us")])
        #expect(KeyboardLayoutCatalog.sessionSources(environment: ["XKB_DEFAULT_LAYOUT": "us,de", "XKB_DEFAULT_VARIANT": ",nodeadkeys"])
            == [InputSource(name: "us"), InputSource(name: "de+nodeadkeys")])
    }

    /// The keys offered are options XKB has, where its list is installed.
    @Test(.enabled(if: FileManager.default.fileExists(atPath: "/usr/share/X11/xkb/rules/evdev.lst")))
    func theInstalledListHasTheKeysOffered() throws {
        let catalog = KeyboardLayoutCatalog.installed(environment: [:])
        #expect(catalog.layouts.count > 100)
        #expect(catalog.title(of: InputSource(name: "us")) == "English (US)")
        let list = try String(contentsOfFile: "/usr/share/X11/xkb/rules/evdev.lst", encoding: .utf8)
        let options = Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
        for (group, choices) in [("compose", KeyChoice.compose), ("lv3", KeyChoice.alternateCharacters)] {
            for choice in choices where !choice.id.isEmpty {
                #expect(options.contains("\(group):\(choice.id)"))
            }
        }
    }
}

// MARK: - The sidebar

@Test func panesAreFoundByWhatTheyChange() {
    #expect(SettingsPane.groups(matching: "").flatMap(\.panes) == SettingsPane.groups.flatMap(\.panes))
    #expect(SettingsPane.groups(matching: "natural scroll").flatMap(\.panes) == [.mouse])
    #expect(SettingsPane.groups(matching: "Layout").flatMap(\.panes) == [.keyboard])
    #expect(SettingsPane.groups(matching: "nothing at all").isEmpty)
}

// MARK: - The bus

#if canImport(DBus)

@Test func inputValuesCrossTheBus() {
    let values: [SettingValue] = [
        .double(-0.5), .strings(["a"]), .strings([]), .stringPairs([.init("xkb", "us")]), .stringPairs([]),
        .stringTriples([.init("Terminal", "foot", "<Super>t")]), .stringTriples([]),
    ]
    for value in values {
        #expect(SettingValue(value.variant) == value)
    }
    #expect(String(SettingValue.stringPairs([]).argument.type) == "a(ss)")
}

@Suite(.enabled(if: PrivateBus.isAvailable, "Needs dbus-daemon"), .serialized)
struct PointingDeviceClientTests {

    @Test func readsTheKindsAndHearsThemChange() async throws {
        let bus = try await PrivateBus.start()
        defer { bus.stop() }
        let server = try await DBusConnection.connect(to: bus.address)
        await server.export(DBusExportedObject([
            DBusInterfaceImplementation(
                name: DesktopBus.windowServerInterface,
                methods: [
                    .init(name: DesktopBus.getPointingDevices, outputSignature: DBusSignature(rawValue: "as")!) { _ in
                        // One of a kind from a later window server isn't known.
                        [SettingValue.strings(["mouse", "pointing-stick", "trackball"]).argument]
                    },
                ]
            ),
        ]), at: DesktopBus.windowServerPath)
        let client = try await PointingDeviceClient.connect(address: bus.address)
        #expect(await client.read() == nil)
        var changes = await client.changes().makeAsyncIterator()
        try await server.requestName(DesktopBus.windowServerName)
        #expect(await changes.next() != nil)
        #expect(await client.read() == [.mouse, .pointingStick])
        try await server.emit(
            DBusMessage.Signal(
                path: DesktopBus.windowServerPath,
                interface: DesktopBus.windowServerInterface,
                name: DesktopBus.pointingDevicesChanged
            ),
            arguments: [SettingValue.strings([]).argument]
        )
        #expect(await changes.next() != nil)
        await client.close()
        await server.close()
    }
}

#endif
