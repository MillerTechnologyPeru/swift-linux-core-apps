//
//  SystemStateTests.swift
//  CoreApps
//
//  What the Wi-Fi, Bluetooth and Power panes work out from what
//  NetworkManager, BlueZ, UPower and power-profiles-daemon say.
//

import Testing
@testable import SettingsCore

// MARK: - Wi-Fi

@Test func tellsWhatANetworkTakesToJoin() {
    #expect(WiFiNetwork.security(flags: 0, wpa: 0, rsn: 0) == .open)
    #expect(WiFiNetwork.security(flags: 1, wpa: 0, rsn: 0x188) == .password)
    #expect(WiFiNetwork.security(flags: 1, wpa: 0x100, rsn: 0) == .password)
    #expect(WiFiNetwork.security(flags: 1, wpa: 0, rsn: 0x400) == .sae)
    // WPA2 and WPA3 together join with a password.
    #expect(WiFiNetwork.security(flags: 1, wpa: 0, rsn: 0x500) == .password)
    #expect(WiFiNetwork.security(flags: 1, wpa: 0, rsn: 0x288) == .other)
    // WEP.
    #expect(WiFiNetwork.security(flags: 1, wpa: 0, rsn: 0) == .other)
}

@Test func makesNetworksOfAccessPoints() {
    let accessPoints: [WiFiState.AccessPoint] = [
        .init(path: "/ap/1", device: "/d", ssid: "Home", strength: 40, flags: 1, rsnFlags: 0x188),
        .init(path: "/ap/2", device: "/d", ssid: "Home", strength: 82, flags: 1, rsnFlags: 0x188),
        .init(path: "/ap/3", device: "/d", ssid: "Cafe", strength: 64, isActive: true),
        .init(path: "/ap/4", device: "/d", ssid: "", strength: 99),
        .init(path: "/ap/5", device: "/d", ssid: "Office", strength: 200, flags: 1, rsnFlags: 0x288),
        .init(path: "/ap/6", device: "/d", ssid: "Cafe", strength: 90),
    ]
    let networks = WiFiState.networks(from: accessPoints, saved: ["Home": "/saved/1"])
    // The one the computer is on, then by signal; none for a hidden name.
    #expect(networks.map(\.ssid) == ["Cafe", "Office", "Home"])
    // The access point it's on stands for the network, though another is
    // stronger.
    #expect(networks[0].accessPoint == "/ap/3")
    #expect(networks[0].isActive)
    #expect(networks[1].strength == 100)
    #expect(networks[2].accessPoint == "/ap/2")
    #expect(networks[2].saved == "/saved/1")
}

@Test func asksForAPasswordOnlyWhenOneIsNeeded() {
    var network = WiFiNetwork(ssid: "Home", strength: 80, security: .password)
    #expect(network.needsPassword)
    #expect(network.canJoin)
    #expect(network.detail == "Secured · Strong signal")
    network.saved = "/saved/1"
    #expect(!network.needsPassword)
    #expect(network.detail == "Saved · Strong signal")
    network.isActive = true
    #expect(network.detail == "Connected · Strong signal")

    let open = WiFiNetwork(ssid: "Cafe", strength: 50, security: .open)
    #expect(!open.needsPassword)
    #expect(open.detail == "Open · Fair signal")

    var office = WiFiNetwork(ssid: "Office", strength: 10, security: .other)
    #expect(!office.canJoin)
    #expect(!office.needsPassword)
    #expect(office.detail == "Can't be joined from here · Weak signal")
    // Set up elsewhere, it joins with what's saved.
    office.saved = "/saved/2"
    #expect(office.canJoin)
}

@Test func saysWhyThereIsNoWiFi() {
    var state = WiFiState()
    #expect(state.note?.contains("NetworkManager") == true)
    state.hasService = true
    #expect(state.note == "This computer has no Wi-Fi.")
    state.hasDevice = true
    #expect(state.note == nil)
}

// MARK: - Bluetooth

@Test func sortsPairedAndNearbyDevices() {
    let state = BluetoothState(adapter: "/org/bluez/hci0", isPowered: true, devices: [
        .init(path: "/d/1", name: "mouse", isPaired: true),
        .init(path: "/d/2", name: "Headphones", isPaired: true, isConnected: true, icon: "audio-headset", battery: 80),
        .init(path: "/d/3", name: "Keyboard", isPaired: true),
        .init(path: "/d/4", name: "Speaker", signal: -70),
        .init(path: "/d/5", name: "", address: "00:11:22:33:44:55", signal: -30),
        .init(path: "/d/6", name: "Watch", signal: -50),
        .init(path: "/d/7", name: "Controller"),
    ])
    #expect(state.paired.map(\.name) == ["Headphones", "Keyboard", "mouse"])
    // The loudest first, the unheard last, and none with only an address.
    #expect(state.nearby.map(\.name) == ["Watch", "Speaker", "Controller"])
    #expect(state.paired[0].detail == "Headphones · Connected · 80%")
    #expect(state.paired[1].detail == "Not Connected")
    #expect(state.nearby[0].detail == "")
    #expect(state.note == nil)
}

@Test func namesADeviceWithNoName() {
    #expect(BluetoothDevice(path: "/d/1", name: "", address: "00:11:22:33:44:55").title == "00:11:22:33:44:55")
    #expect(BluetoothDevice(path: "/d/1", name: "").title == "Device")
    #expect(BluetoothDevice(path: "/d/1", name: "Mouse", icon: "input-mouse").kind == "Mouse")
    #expect(BluetoothDevice(path: "/d/1", name: "Thing", icon: "something-new").kind == nil)
    #expect(BluetoothDevice(path: "/d/1", name: "Mouse", icon: "input-mouse").symbolName == "computermouse")
    #expect(BluetoothDevice(path: "/d/1", name: "TV", icon: "video-display").symbolName == "tv")
    #expect(BluetoothDevice(path: "/d/1", name: "Thing", icon: "something-new").symbolName == "dot.radiowaves.left.and.right")
}

@Test func saysWhyThereIsNoBluetooth() {
    #expect(BluetoothState().note?.contains("BlueZ") == true)
    #expect(BluetoothState(adapter: nil).note == "This computer has no Bluetooth.")
}

@Test func showsAndReadsPasskeys() {
    #expect(BluetoothPairingPrompt.code(passkey: 123456) == "123456")
    #expect(BluetoothPairingPrompt.code(passkey: 42) == "000042")
    #expect(BluetoothPairingPrompt.code(passkey: 0) == "000000")
    #expect(BluetoothPairingPrompt.passkey("123456") == 123456)
    #expect(BluetoothPairingPrompt.passkey(" 000 042 ") == 42)
    #expect(BluetoothPairingPrompt.passkey("") == nil)
    #expect(BluetoothPairingPrompt.passkey("1234567") == nil)
    #expect(BluetoothPairingPrompt.passkey("12a456") == nil)
    #expect(BluetoothPairingPrompt.passkey("-12345") == nil)
}

@Test func saysWhatAPairingAsks() {
    func prompt(_ kind: BluetoothPairingPrompt.Kind) -> BluetoothPairingPrompt {
        BluetoothPairingPrompt(id: 1, device: "/d/1", kind: kind)
    }
    #expect(prompt(.confirm(code: "123456")).message(deviceName: "Keyboard") == "Check that Keyboard shows 123456.")
    #expect(prompt(.confirm(code: "123456")).asksForAnswer)
    #expect(!prompt(.confirm(code: "123456")).asksForText)
    #expect(!prompt(.display(code: "123456")).asksForAnswer)
    #expect(prompt(.enterPIN).asksForText)
    #expect(prompt(.enterPasskey).asksForText)
    #expect(prompt(.authorize).asksForAnswer)
}

// MARK: - Power

@Test func ordersPowerModes() {
    let state = PowerState(modes: [.performance, .balanced, .powerSaver, .balanced], activeMode: .balanced)
    #expect(state.modes == [.powerSaver, .balanced, .performance])
    #expect(state.hasModes)
    #expect(!PowerState(modes: [.balanced]).hasModes)
    #expect(!PowerState().hasModes)
}

@Test func saysWhatSlowsTheComputer() {
    var state = PowerState(modes: [.balanced, .performance], activeMode: .performance, degraded: "high-operating-temperature")
    #expect(state.degradedTitle == "Slowed while it's too warm.")
    state.degraded = "lap-detected"
    #expect(state.degradedTitle == "Slowed while it's on a lap.")
    state.degraded = ""
    #expect(state.degradedTitle == nil)
    // Only when it's asked for its best.
    state.degraded = "lap-detected"
    state.activeMode = .balanced
    #expect(state.degradedTitle == nil)
}

@Test func describesTheBattery() {
    #expect(Battery(percentage: 79.6, charge: .discharging, secondsToEmpty: 7500).levelTitle == "80%")
    #expect(Battery(percentage: 80, charge: .discharging, secondsToEmpty: 7500).statusTitle == "On battery, 2:05 remaining")
    #expect(Battery(percentage: 80, charge: .discharging).statusTitle == "On battery")
    #expect(Battery(percentage: 40, charge: .charging, secondsToFull: 1800).statusTitle == "Charging, 0:30 until full")
    #expect(Battery(percentage: 100, charge: .full).statusTitle == "Fully charged")
    #expect(Battery(percentage: 100, charge: .full).isOnPowerAdapter)
    #expect(!Battery(percentage: 50, charge: .discharging).isOnPowerAdapter)
    #expect(Battery(percentage: 140).percentage == 100)
    #expect(Battery(percentage: 100).symbolName == "battery.100percent")
    #expect(Battery(percentage: 50).symbolName == "battery.50percent")
    #expect(Battery(percentage: 5).symbolName == "battery.0percent")
    #expect(Battery(percentage: 5, charge: .charging).symbolName == "battery.100percent.bolt")
}

// MARK: - Idleness

@Test func offersScreenOffDelays() {
    #expect(ScreenOffDelay.choices(current: 300) == ScreenOffDelay.delays)
    #expect(ScreenOffDelay.choices(current: nil) == ScreenOffDelay.delays)
    #expect(ScreenOffDelay.choices(current: 0) == ScreenOffDelay.delays)
    // One set elsewhere is among them, in its place, with never last.
    #expect(ScreenOffDelay.choices(current: 240) == [60, 120, 240, 300, 600, 900, 1800, 3600, 0])
    #expect(ScreenOffDelay.choices(current: 7200).suffix(2) == [7200, 0])
    #expect(ScreenOffDelay.title(0) == "Never")
    #expect(ScreenOffDelay.title(60) == "1 minute")
    #expect(ScreenOffDelay.title(300) == "5 minutes")
    #expect(ScreenOffDelay.title(3600) == "1 hour")
    #expect(ScreenOffDelay.title(7200) == "2 hours")
    #expect(ScreenOffDelay.title(45) == "45 seconds")
    #expect(ScreenOffDelay.title(90) == "1 min 30 s")
}

@Test func readsAndWritesTheEffectsSetting() {
    var appearance = DesktopAppearance()
    #expect(appearance.effects == nil)
    #expect(appearance.value(for: .effects) == nil)
    let changed = appearance.apply(namespace: "org.pureswift.cacao", key: "effects", value: .bool(false))
    #expect(changed)
    #expect(appearance.effects == false)
    #expect(appearance.value(for: .effects) == .bool(false))
    #expect(SettingKey.namespaces.contains("org.pureswift.cacao"))
    // A value of another type, or the key in another namespace, is ignored.
    let wrongType = appearance.apply(namespace: "org.pureswift.cacao", key: "effects", value: .uint32(1))
    appearance.apply(namespace: "org.freedesktop.appearance", key: "effects", value: .bool(true))
    #expect(!wrongType)
    #expect(appearance.effects == false)
    // Turning them on is one change to send.
    var wanted = appearance
    wanted.effects = true
    let changes = wanted.changes(from: appearance)
    #expect(changes.count == 1)
    #expect(changes.first?.key == .effects)
}

@Test func readsAndWritesIdleSettings() {
    var appearance = DesktopAppearance()
    let delayChanged = appearance.apply(namespace: "org.gnome.desktop.session", key: "idle-delay", value: .uint32(600))
    let lockChanged = appearance.apply(namespace: "org.gnome.desktop.screensaver", key: "lock-enabled", value: .bool(false))
    #expect(delayChanged)
    #expect(lockChanged)
    #expect(appearance.screenOffDelay == 600)
    #expect(appearance.locksWhenIdle == false)
    #expect(appearance.value(for: .idleDelay) == .uint32(600))
    #expect(appearance.value(for: .lockEnabled) == .bool(false))
    // A value of another type, or a key in another namespace, is ignored.
    let wrongType = appearance.apply(namespace: "org.gnome.desktop.session", key: "idle-delay", value: .int32(5))
    let wrongNamespace = appearance.apply(namespace: "org.gnome.desktop.interface", key: "idle-delay", value: .uint32(5))
    #expect(!wrongType)
    #expect(appearance.screenOffDelay == 600)
}

@Test func describesABatterysWear() {
    #expect(BatteryHealth(capacity: 87.4, cycles: 212)?.detail == "It holds 87% of what it did when it was new, after 212 charges.")
    #expect(BatteryHealth(capacity: 104)?.detail == "It holds 100% of what it did when it was new.")
    #expect(BatteryHealth(capacity: 0) == nil)
}
