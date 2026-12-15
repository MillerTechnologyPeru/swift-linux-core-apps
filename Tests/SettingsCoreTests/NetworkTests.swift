//
//  NetworkTests.swift
//  CoreApps
//
//  Addresses, saved connections, VPN files, proxies and QR codes.
//

import Foundation
import Testing
@testable import SettingsCore

#if canImport(DBus)
import DBus
#endif

// MARK: - Addresses

@Test func readsAddresses() throws {
    #expect(IPAddress("192.168.1.5")?.bytes == [192, 168, 1, 5])
    #expect(IPAddress("fe80::1")?.description == "fe80::1")
    #expect(IPAddress("192.168.1") == nil)
    #expect(IPAddress("300.1.1.1") == nil)
    #expect(IPRange("10.0.0.2/8")?.prefix == 8)
    #expect(IPRange("10.0.0.2")?.prefix == 24)
    #expect(IPRange("fd00::2")?.prefix == 64)
    #expect(IPRange("10.0.0.2", alone: true)?.prefix == 32)
    #expect(IPRange("10.0.0.2/33") == nil)
    #expect(IPRange("10.0.0.2/") == nil)
    #expect(IPSettings.items("1.1.1.1, 9.9.9.9  8.8.8.8") == ["1.1.1.1", "9.9.9.9", "8.8.8.8"])
}

@Test func addressesSetByHandAreNeeded() throws {
    var settings = IPSettings(method: .manual)
    #expect(settings.problem(isIPv6: false) != nil)
    settings.addresses = [try #require(IPRange("10.0.0.2/8"))]
    #expect(settings.problem(isIPv6: false) == nil)
    #expect(settings.problem(isIPv6: true) != nil)
    settings.servers = [try #require(IPAddress("2620:fe::fe"))]
    #expect(settings.problem(isIPv6: false) != nil)
}

@Test func speedsAndBandsInWords() {
    var details = ConnectionDetails()
    #expect(details.speedTitle == nil && details.bandTitle == nil)
    details.speed = 1000
    #expect(details.speedTitle == "1 Gb/s")
    details.speed = 2500
    #expect(details.speedTitle == "2.5 Gb/s")
    details.speed = 866
    #expect(details.speedTitle == "866 Mb/s")
    details.frequency = 5180
    #expect(details.bandTitle == "5 GHz")
}

// MARK: - A proxy

@Test func readsProxies() {
    #expect(ProxyAddress("proxy.example.com:8080") == ProxyAddress(host: "proxy.example.com", port: 8080))
    #expect(ProxyAddress("http://10.0.0.1:3128/") == ProxyAddress(host: "10.0.0.1", port: 3128))
    #expect(ProxyAddress("[fe80::1]:1080")?.text == "[fe80::1]:1080")
    #expect(ProxyAddress("") == ProxyAddress(host: "", port: 0))
    #expect(ProxyAddress("proxy.example.com") == nil)
    #expect(ProxyAddress("proxy:99999") == nil)
    #expect(ProxyAddress("a$b:80") == nil)
}

// MARK: - A VPN's file

private let wireGuardText = """
    [Interface]
    # The office
    PrivateKey = yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=
    Address = 10.8.0.2/24, fd08::2/64
    DNS = 10.8.0.1, office.example.com
    MTU = 1420
    PostUp = rm -rf /

    [Peer]
    PublicKey = xTIBA5rboUvnH4htodjb6e697QjLERt1NAB4mZqp8Dg=
    PresharedKey = FpCyhws9cxwWoV4xELtfJvjJN+zQVRPISllRWgeopVE=
    AllowedIPs = 0.0.0.0/0, ::/0
    Endpoint = vpn.example.com:51820
    PersistentKeepalive = 25
    """

@Test func readsWireGuardFiles() throws {
    let file = try WireGuardFile(wireGuardText)
    #expect(file.privateKey == "yAnz5TF+lXXJte14tji3zlMNq+hd2rYUIgJBgB3fBmk=")
    #expect(file.addresses.map(\.description) == ["10.8.0.2/24", "fd08::2/64"])
    #expect(file.servers.map(\.description) == ["10.8.0.1"])
    #expect(file.domains == ["office.example.com"])
    #expect(file.mtu == 1420 && file.port == nil)
    #expect(file.peers.count == 1)
    #expect(file.peers[0].endpoint == "vpn.example.com:51820")
    #expect(file.peers[0].allowed.map(\.description) == ["0.0.0.0/0", "::/0"])
    #expect(file.peers[0].keepalive == 25)
}

@Test func saysWhatsWrongWithAFile() {
    #expect(throws: WireGuardFile.Failure.notOne) { try WireGuardFile("client\ndev tun\n") }
    #expect(throws: WireGuardFile.Failure.notOne) { try WireGuardFile("") }
    #expect(throws: WireGuardFile.Failure.missing("private key")) { try WireGuardFile("[Interface]\nAddress = 10.0.0.1/8") }
    #expect(throws: WireGuardFile.Failure.wrong("PrivateKey")) { try WireGuardFile("[Interface]\nPrivateKey = abc") }
    #expect(WireGuardFile.interfaceName("My Office (Madrid) 2026") == "MyOfficeMadrid2")
    #expect(WireGuardFile.interfaceName("東京") == "wg0")
}

// MARK: - A hotspot

@Test func hotspotsNeedAPassword() {
    #expect(Hotspot.problem(name: "Desk", password: "12345678") == nil)
    #expect(Hotspot.problem(name: "", password: "12345678") != nil)
    #expect(Hotspot.problem(name: "Desk", password: "1234567") != nil)
    #expect(Hotspot.problem(name: "Desk", password: "contraseña") != nil)
    #expect(Hotspot.problem(name: String(repeating: "é", count: 17), password: "12345678") != nil)
    #expect(Hotspot.problem(password: Hotspot.newPassword()) == nil)
}

// MARK: - QR codes

@Test func sharesANetworkAsText() {
    #expect(WiFiNetwork.shareText(name: "Home", password: "a;b\\c") == "WIFI:T:WPA;S:Home;P:a\\;b\\\\c;;")
    #expect(WiFiNetwork.shareText(name: "Café", password: nil, isHidden: true) == "WIFI:T:nopass;S:Café;H:true;;")
}

@Test func drawsQRCodes() throws {
    let code = try #require(QRCode("WIFI:T:WPA;S:Home;P:password;;"))
    #expect(code.size == 29)
    // The three corners a reader looks for, and the one module that's
    // always dark.
    for (x, y) in [(0, 0), (22, 0), (0, 22)] {
        #expect(code.isDark(x, y) && !code.isDark(x + 1, y + 1) && code.isDark(x + 3, y + 3))
    }
    #expect(code.isDark(8, 21))
    #expect(QRCode(String(repeating: "a", count: 412))?.size == 77)
    #expect(QRCode(String(repeating: "a", count: 413)) == nil)
}

#if canImport(DBus)

// MARK: - Saved connections

@Test func changesOnlyWhatWasChanged() throws {
    var settings = NetworkSettings([
        "connection": ["id": .string("Home"), "uuid": .string("u"), "timestamp": .uint64(5)],
        "802-11-wireless": ["ssid": NetworkSettings.bytes("Home".utf8)],
        "ipv4": ["method": .string("auto"), "dns-search": NetworkSettings.strings(["lan"]), "addresses": NetworkSettings.array(.array(.uint32), [])],
        "ipv6": ["method": .string("link-local")],
    ])
    settings = try #require(NetworkSettings(settings.argument))
    var options = settings.options
    #expect(options == ConnectionOptions(name: "Home", ipv6: IPSettings(method: .other("link-local"))))
    options.isLimited = true
    options.ipv4 = IPSettings(
        method: .manual, addresses: [try #require(IPRange("10.0.0.2/8"))], gateway: IPAddress("10.0.0.1"),
        servers: [try #require(IPAddress("1.2.3.4"))]
    )
    settings.options = options
    let read = try #require(NetworkSettings(settings.argument))
    #expect(read.options == options)
    #expect(read["connection", "timestamp"] == .uint64(5))
    #expect(read["connection", "autoconnect"] == nil)
    #expect(read["ipv4", "dns-search"] != nil)
    #expect(read["ipv4", "addresses"] == nil)
    #expect(read["ipv6", "method"] == .string("link-local"))
    #expect(read["ipv4", "dns"] == NetworkSettings.array(.uint32, [.uint32(UInt32(bigEndian: 0x0102_0304))]))
}

@Test func choosesNameServersOverTheNetworks() throws {
    var settings = NetworkSettings()
    settings.setIP(IPSettings(servers: [try #require(IPAddress("fd00::1"))]), isIPv6: true)
    #expect(settings["ipv6", "ignore-auto-dns"] == .boolean(true))
    #expect(settings.ip(isIPv6: true).servers.map(\.description) == ["fd00::1"])
    settings.setIP(IPSettings(), isIPv6: true)
    #expect(settings["ipv6", "ignore-auto-dns"] == nil)
    #expect(settings["ipv6", "dns"] == nil)
}

@Test func hotspotsArentNetworksToJoin() {
    #expect(WiFiClient.savedSSID(NetworkClient.hotspot(name: "Desk", password: "12345678").argument) == nil)
    #expect(WiFiClient.savedSSID(NetworkClient.hiddenNetwork(name: "Attic", security: .open, password: nil).argument) == "Attic")
}

/// Against a NetworkManager of the tests' own, on the bus named in
/// `NETWORK_MANAGER_TEST_BUS`, which root there may change.
@Test(.enabled(if: ProcessInfo.processInfo.environment["NETWORK_MANAGER_TEST_BUS"] != nil))
func aRealNetworkManagerTakesIt() async throws {
    let client = try await NetworkClient.connect(address: ProcessInfo.processInfo.environment["NETWORK_MANAGER_TEST_BUS"])
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("Office test.conf")
    try wireGuardText.write(to: file, atomically: true, encoding: .utf8)
    try await client.addVPN(from: file)
    var vpn = try #require(await client.read().vpns.first { $0.name == "Office test" })
    #expect(vpn.kind == "WireGuard" && vpn.status == .off)

    var options = try #require(await client.options(of: vpn.id))
    #expect(options.ipv4.addresses.map(\.description) == ["10.8.0.2/24"])
    #expect(options.ipv4.servers.map(\.description) == ["10.8.0.1"])
    #expect(!options.joinsAutomatically)
    options.isLimited = true
    options.ipv4.servers = [try #require(IPAddress("9.9.9.9"))]
    try await client.setOptions(options, of: vpn.id)
    #expect(await client.options(of: vpn.id) == options)

    try await client.setConnected(true, vpn)
    vpn = try #require(await client.read().vpns.first { $0.id == vpn.id })
    #expect(vpn.status == .connected)
    // The addresses are on the interface a moment after it's up.
    for _ in 0..<20 where await client.details(of: vpn.id)?.addresses.contains("10.8.0.2") != true {
        try await Task.sleep(for: .milliseconds(100))
    }
    let details = try #require(await client.details(of: vpn.id))
    #expect(details.addresses.contains("10.8.0.2") && details.addresses.contains("fd08::2"))
    #expect(details.servers.contains("9.9.9.9"))
    try await client.setConnected(false, vpn)
    try await client.forget(vpn.id)

    // Neither has a Wi-Fi device there, but both are kept.
    for settings in [
        NetworkClient.hotspot(name: "Desk", password: "12345678"),
        NetworkClient.hiddenNetwork(name: "Attic", security: .password, password: "12345678"),
    ] {
        let saved = try await client.add(settings)
        #expect(try await client.password(of: saved) == "12345678")
        var options = try #require(await client.options(of: saved))
        options.name = "Renamed"
        try await client.setOptions(options, of: saved)
        #expect(await client.options(of: saved)?.name == "Renamed")
        // Changing the rest leaves the password.
        #expect(try await client.password(of: saved) == "12345678")
        try await client.forget(saved)
    }
    #expect(await !client.read().vpns.contains { $0.id == vpn.id })
    await client.close()
}

#endif
