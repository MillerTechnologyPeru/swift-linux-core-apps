//
//  ConnectionSettings.swift
//  CoreApps
//

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// An address on the Internet, of either kind.
public struct IPAddress: Hashable, Sendable, CustomStringConvertible {

    /// 4 of them, or 16.
    public let bytes: [UInt8]

    public var isIPv6: Bool { bytes.count == 16 }

    public init?(_ text: String) {
        let isIPv6 = text.contains(":")
        var bytes = [UInt8](repeating: 0, count: isIPv6 ? 16 : 4)
        guard inet_pton(isIPv6 ? AF_INET6 : AF_INET, text, &bytes) == 1 else { return nil }
        self.bytes = bytes
    }

    public init?(bytes: [UInt8]) {
        guard bytes.count == 4 || bytes.count == 16 else { return nil }
        self.bytes = bytes
    }

    public var description: String {
        var text = [CChar](repeating: 0, count: 64)
        guard inet_ntop(isIPv6 ? AF_INET6 : AF_INET, bytes, &text, socklen_t(text.count)) != nil else { return "" }
        return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}

/// An address and how much of it is the network's: `192.168.1.5/24`.
public struct IPRange: Hashable, Sendable, CustomStringConvertible {

    public var address: IPAddress

    public var prefix: Int

    public init(address: IPAddress, prefix: Int) {
        self.address = address
        self.prefix = prefix
    }

    /// Without a length, the one a home's network has, or `alone` for the
    /// address by itself.
    public init?(_ text: String, alone: Bool = false) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let address = IPAddress(String(parts[0])) else { return nil }
        let whole = address.bytes.count * 8
        guard let prefix = parts.count == 2 ? Int(parts[1]) : alone ? whole : address.isIPv6 ? 64 : 24,
              (0...whole).contains(prefix)
        else { return nil }
        self.init(address: address, prefix: prefix)
    }

    public var description: String { "\(address)/\(prefix)" }
}

/// How a connection gets its addresses, of one kind.
public struct IPSettings: Hashable, Sendable {

    public enum Method: Hashable, Sendable {

        /// From the network.
        case automatic

        /// As they're written here.
        case manual

        /// None.
        case off

        /// Another of NetworkManager's, such as `shared` or `link-local`,
        /// which is left as it is.
        case other(String)
    }

    public var method: Method

    public var addresses: [IPRange]

    public var gateway: IPAddress?

    /// The name servers, in place of the network's when there are any.
    public var servers: [IPAddress]

    public init(method: Method = .automatic, addresses: [IPRange] = [], gateway: IPAddress? = nil, servers: [IPAddress] = []) {
        self.method = method
        self.addresses = addresses
        self.gateway = gateway
        self.servers = servers
    }

    /// Why they won't do, or `nil` when they will.
    public func problem(isIPv6: Bool) -> String? {
        let kind = isIPv6 ? "IPv6" : "IPv4"
        if method == .manual, addresses.isEmpty {
            return "\(kind) needs an address when it's set by hand."
        }
        let all = addresses.map(\.address) + [gateway].compactMap(\.self) + servers
        return all.allSatisfy { $0.isIPv6 == isIPv6 } ? nil : "An address isn't an \(kind) address."
    }

    /// The parts of a list as it's typed: with commas, spaces or both.
    public static func items(_ text: String) -> [String] {
        text.split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init)
    }
}

/// What the user chooses for a saved connection.
public struct ConnectionOptions: Hashable, Sendable {

    public var name: String

    /// Whether it's joined by itself.
    public var joinsAutomatically: Bool

    /// Whether what goes over it is counted or paid for, so apps hold back.
    public var isLimited: Bool

    public var ipv4: IPSettings

    public var ipv6: IPSettings

    public init(
        name: String = "", joinsAutomatically: Bool = true, isLimited: Bool = false,
        ipv4: IPSettings = IPSettings(), ipv6: IPSettings = IPSettings()
    ) {
        self.name = name
        self.joinsAutomatically = joinsAutomatically
        self.isLimited = isLimited
        self.ipv4 = ipv4
        self.ipv6 = ipv6
    }
}

/// What a connection that's up has.
public struct ConnectionDetails: Hashable, Sendable {

    public var addresses: [String] = []

    public var gateways: [String] = []

    public var servers: [String] = []

    /// The device's own address on the local network.
    public var hardwareAddress: String?

    /// In megabits a second.
    public var speed: UInt32?

    /// A Wi-Fi network's channel, in megahertz.
    public var frequency: UInt32?

    public init() { }

    public var speedTitle: String? {
        speed.map { $0 >= 1000 && $0 % 100 == 0 ? ($0 % 1000 == 0 ? "\($0 / 1000)" : "\($0 / 1000).\($0 % 1000 / 100)") + " Gb/s" : "\($0) Mb/s" }
    }

    public var bandTitle: String? {
        switch frequency ?? 0 {
        case 2400..<2500: "2.4 GHz"
        case 4900..<5900: "5 GHz"
        case 5900..<7200: "6 GHz"
        default: nil
        }
    }
}

#if canImport(DBus)

import DBus

/// A connection as NetworkManager keeps it, `a{sa{sv}}`: every group of
/// settings, with those not known here as they came.
struct NetworkSettings {

    var groups: [String: [String: DBusMessageArgument]]

    init(_ groups: [String: [String: DBusMessageArgument]] = [:]) {
        self.groups = groups
    }

    init?(_ argument: DBusMessageArgument?) {
        guard case let .dictionary(dictionary)? = argument else { return nil }
        groups = [:]
        for group in dictionary {
            guard let name = group.key.stringValue, case let .dictionary(values) = group.value else { return nil }
            groups[name] = Self.values(values)
        }
    }

    static func values(_ dictionary: DBusMessageArgument.Dictionary) -> [String: DBusMessageArgument] {
        var values: [String: DBusMessageArgument] = [:]
        for entry in dictionary {
            guard let key = entry.key.stringValue else { continue }
            if case let .variant(variant) = entry.value {
                values[key] = variant.element
            } else {
                values[key] = entry.value
            }
        }
        return values
    }

    /// An `a{sv}`.
    static func dictionary(_ values: [String: DBusMessageArgument]) -> DBusMessageArgument {
        let entries = values.sorted { $0.key < $1.key }.map {
            DBusMessageArgument.Dictionary.Entry(key: .string($0.key), value: .variant(.init($0.value)))
        }
        return .dictionary(.init(keyType: .string, valueType: .variant, entries)!)
    }

    static func array(_ type: DBusSignature.ValueType, _ elements: [DBusMessageArgument]) -> DBusMessageArgument {
        .array(.init(type: type, elements)!)
    }

    static func strings(_ strings: [String]) -> DBusMessageArgument {
        array(.string, strings.map(DBusMessageArgument.string))
    }

    static func bytes(_ bytes: some Sequence<UInt8>) -> DBusMessageArgument {
        array(.byte, bytes.map(DBusMessageArgument.byte))
    }

    private static let groupType = DBusSignature.ValueType.dictionary(DBusSignature.DictionaryType(key: .string, value: .variant)!)

    var argument: DBusMessageArgument {
        let entries = groups.sorted { $0.key < $1.key }.map {
            DBusMessageArgument.Dictionary.Entry(key: .string($0.key), value: Self.dictionary($0.value))
        }
        return .dictionary(.init(keyType: .string, valueType: Self.groupType, entries)!)
    }

    subscript(group: String, key: String) -> DBusMessageArgument? {
        get { groups[group]?[key] }
        set { groups[group, default: [:]][key] = newValue }
    }

    var id: String { self["connection", "id"]?.stringValue ?? "" }

    var type: String { self["connection", "type"]?.stringValue ?? "" }

    // MARK: What the user chooses

    var options: ConnectionOptions {
        get {
            var options = ConnectionOptions(name: id, ipv4: ip(isIPv6: false), ipv6: ip(isIPv6: true))
            options.joinsAutomatically = self["connection", "autoconnect"] != .boolean(false)
            options.isLimited = self["connection", "metered"] == .int32(1)
            return options
        }
        set {
            let old = options
            // A name that's left alone, and settings that are, stay as they
            // came.
            if newValue.name != old.name { self["connection", "id"] = .string(newValue.name) }
            if newValue.joinsAutomatically != old.joinsAutomatically {
                self["connection", "autoconnect"] = .boolean(newValue.joinsAutomatically)
            }
            if newValue.isLimited != old.isLimited {
                // Unknown, for NetworkManager to guess, rather than never.
                self["connection", "metered"] = .int32(newValue.isLimited ? 1 : 0)
            }
            if newValue.ipv4 != old.ipv4 { setIP(newValue.ipv4, isIPv6: false) }
            if newValue.ipv6 != old.ipv6 { setIP(newValue.ipv6, isIPv6: true) }
        }
    }

    func ip(isIPv6: Bool) -> IPSettings {
        let values = groups[isIPv6 ? "ipv6" : "ipv4"] ?? [:]
        var settings = IPSettings()
        switch values["method"]?.stringValue ?? "auto" {
        case "auto": settings.method = .automatic
        case "manual": settings.method = .manual
        case "disabled", "ignore": settings.method = .off
        case let method: settings.method = .other(method)
        }
        settings.addresses = Self.addresses(values["address-data"])
        settings.gateway = values["gateway"]?.stringValue.flatMap(IPAddress.init)
        if case let .array(servers)? = values["dns-data"] {
            settings.servers = servers.compactMap { $0.stringValue.flatMap(IPAddress.init) }
        } else if case let .array(servers)? = values["dns"] {
            settings.servers = servers.compactMap(Self.address)
        }
        return settings
    }

    mutating func setIP(_ settings: IPSettings, isIPv6: Bool) {
        var values = groups[isIPv6 ? "ipv6" : "ipv4"] ?? [:]
        // The old names for the same would be taken over the new.
        for key in ["addresses", "address-data", "gateway", "dns", "dns-data"] { values[key] = nil }
        switch settings.method {
        case .automatic: values["method"] = .string("auto")
        case .manual: values["method"] = .string("manual")
        case .off: values["method"] = .string("disabled")
        case let .other(name): values["method"] = .string(name)
        }
        if settings.method != .off, settings.method != .automatic, !settings.addresses.isEmpty {
            values["address-data"] = Self.array(.dictionary(.init(key: .string, value: .variant)!), settings.addresses.map {
                Self.dictionary(["address": .string("\($0.address)"), "prefix": .uint32(UInt32($0.prefix))])
            })
            values["gateway"] = settings.gateway.map { .string("\($0)") }
        }
        if settings.method != .off, !settings.servers.isEmpty {
            // This one every NetworkManager knows.
            values["dns"] = Self.array(isIPv6 ? .array(.byte) : .uint32, settings.servers.map(Self.argument))
        }
        values["ignore-auto-dns"] = settings.method == .automatic && !settings.servers.isEmpty ? .boolean(true) : nil
        groups[isIPv6 ? "ipv6" : "ipv4"] = values
    }

    /// An address from its bytes, or from a number they're as they go over
    /// the network.
    private static func address(_ argument: DBusMessageArgument) -> IPAddress? {
        switch argument {
        case let .uint32(number):
            let number = UInt32(bigEndian: number)
            return IPAddress(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: number >> $0) })
        case let .array(bytes):
            return IPAddress(bytes: bytes.compactMap { element in
                guard case let .byte(byte) = element else { return nil }
                return byte
            })
        default:
            return nil
        }
    }

    private static func argument(_ address: IPAddress) -> DBusMessageArgument {
        address.isIPv6 ? bytes(address.bytes) : .uint32(address.bytes.reduce(0) { $0 << 8 | UInt32($1) }.bigEndian)
    }

    /// An `aa{sv}` of addresses, as settings and a device's own both are.
    static func addresses(_ argument: DBusMessageArgument?) -> [IPRange] {
        guard case let .array(array)? = argument else { return [] }
        return array.compactMap { element in
            guard case let .dictionary(dictionary) = element else { return nil }
            let values = values(dictionary)
            guard let address = values["address"]?.stringValue.flatMap(IPAddress.init), case let .uint32(prefix)? = values["prefix"] else {
                return nil
            }
            return IPRange(address: address, prefix: Int(prefix))
        }
    }
}

#endif
