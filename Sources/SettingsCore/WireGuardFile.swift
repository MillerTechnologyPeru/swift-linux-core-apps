//
//  WireGuardFile.swift
//  CoreApps
//

import Foundation

/// A VPN as WireGuard's own tools write it in a `.conf` file, which is how
/// a provider or an office hands one out.
public struct WireGuardFile: Hashable, Sendable {

    public struct Peer: Hashable, Sendable {
        public var publicKey = ""
        public var presharedKey: String?
        public var endpoint: String?
        public var allowed: [IPRange] = []
        public var keepalive: UInt32?
    }

    public var privateKey = ""

    public var addresses: [IPRange] = []

    public var servers: [IPAddress] = []

    /// The domains names are looked up in.
    public var domains: [String] = []

    public var port: UInt32?

    public var mtu: UInt32?

    public var peers: [Peer] = []

    /// Why a file isn't one.
    public enum Failure: Error, Hashable, Sendable, CustomStringConvertible {

        case notOne

        /// Something in it can't be read, by its name.
        case wrong(String)

        case missing(String)

        public var description: String {
            switch self {
            case .notOne: "This isn't a WireGuard file."
            case let .wrong(name): "The file's \(name) can't be read."
            case let .missing(name): "The file has no \(name)."
            }
        }
    }

    public init(_ text: String) throws(Failure) {
        var section = ""
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                section = line.lowercased()
                guard section == "[interface]" || section == "[peer]" else { throw .notOne }
                if section == "[peer]" { peers.append(Peer()) }
                continue
            }
            // Keys end in an equals sign of their own.
            guard !section.isEmpty, let split = line.firstIndex(of: "=") else { throw .notOne }
            let name = line[..<split].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: split)...].trimmingCharacters(in: .whitespaces)
            if section == "[interface]" {
                try takeInterface(name, value)
            } else {
                try takePeer(name, value)
            }
        }
        guard !section.isEmpty else { throw .notOne }
        if privateKey.isEmpty { throw .missing("private key") }
        if addresses.isEmpty { throw .missing("address") }
        if peers.isEmpty || peers.contains(where: \.publicKey.isEmpty) { throw .missing("peer") }
    }

    private mutating func takeInterface(_ name: String, _ value: String) throws(Failure) {
        switch name.lowercased() {
        case "privatekey":
            privateKey = try Self.key(value, name)
        case "address":
            addresses += try Self.ranges(value, name)
        case "dns":
            for item in IPSettings.items(value) {
                if let server = IPAddress(item) { servers.append(server) } else { domains.append(item) }
            }
        case "listenport":
            port = try Self.number(value, name)
        case "mtu":
            mtu = try Self.number(value, name)
        default:
            // What wg-quick runs, and where it puts routes, isn't
            // NetworkManager's to do.
            break
        }
    }

    private mutating func takePeer(_ name: String, _ value: String) throws(Failure) {
        let last = peers.count - 1
        switch name.lowercased() {
        case "publickey":
            peers[last].publicKey = try Self.key(value, name)
        case "presharedkey":
            peers[last].presharedKey = try Self.key(value, name)
        case "endpoint":
            peers[last].endpoint = value
        case "allowedips":
            peers[last].allowed += try Self.ranges(value, name)
        case "persistentkeepalive":
            peers[last].keepalive = value.lowercased() == "off" ? nil : try Self.number(value, name)
        default:
            break
        }
    }

    private static func key(_ value: String, _ name: String) throws(Failure) -> String {
        guard Data(base64Encoded: value)?.count == 32 else { throw .wrong(name) }
        return value
    }

    private static func number(_ value: String, _ name: String) throws(Failure) -> UInt32 {
        guard let number = UInt16(value) else { throw .wrong(name) }
        return UInt32(number)
    }

    private static func ranges(_ value: String, _ name: String) throws(Failure) -> [IPRange] {
        var ranges: [IPRange] = []
        for item in IPSettings.items(value) {
            guard let range = IPRange(item, alone: true) else { throw .wrong(name) }
            ranges.append(range)
        }
        return ranges
    }

    /// A name for the interface made of the file's: Linux has at most 15
    /// characters for one.
    public static func interfaceName(_ file: String) -> String {
        let name = String(file.unicodeScalars.filter { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_") }.map(Character.init).prefix(15))
        return name.isEmpty ? "wg0" : name
    }
}
