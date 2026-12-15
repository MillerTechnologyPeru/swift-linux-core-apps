//
//  ProxySettings.swift
//  CoreApps
//

import Foundation

/// How a proxy is found, by GNOME's names.
public enum ProxyMode: String, SettingRepresentable {
    case none
    case manual
    case auto
}

/// Where a proxy is, as it's typed: `proxy.example.com:8080`.
public struct ProxyAddress: Hashable, Sendable {

    public var host: String

    public var port: Int32

    public init(host: String, port: Int32) {
        self.host = host
        self.port = port
    }

    /// `nil` for text that isn't a host and a port. Empty text is no proxy.
    public init?(_ text: String) {
        var text = text.filter { !$0.isWhitespace }
        if let scheme = text.range(of: "://") { text.removeSubrange(..<scheme.upperBound) }
        while text.hasSuffix("/") { text.removeLast() }
        if text.isEmpty {
            self.init(host: "", port: 0)
            return
        }
        guard let colon = text.lastIndex(of: ":"), let port = UInt16(text[text.index(after: colon)...]), port > 0 else { return nil }
        var host = String(text[..<colon])
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        guard !host.isEmpty, host.utf8.allSatisfy({ byte in
            byte < 128 && (Character(UnicodeScalar(byte)).isLetter || Character(UnicodeScalar(byte)).isNumber || "-._:".utf8.contains(byte))
        }) else { return nil }
        self.init(host: host, port: Int32(port))
    }

    public var text: String {
        host.isEmpty ? "" : (host.contains(":") ? "[\(host)]" : host) + ":\(port)"
    }
}

public extension DesktopValues {

    static let proxyNamespace = "org.gnome.system.proxy"
}

public extension DesktopKey<ProxyMode> {

    static let proxyMode = DesktopKey(DesktopValues.proxyNamespace, "mode")
}

public extension DesktopKey<[String]> {

    /// What's reached without a proxy.
    static let proxyIgnoredHosts = DesktopKey(DesktopValues.proxyNamespace, "ignore-hosts")
}

/// What a proxy is for.
public enum ProxyKind: String, CaseIterable, Identifiable, Sendable {
    case http
    case https
    case socks

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .http: "Web"
        case .https: "Secure Web"
        case .socks: "Other (SOCKS)"
        }
    }

    public var namespace: String { DesktopValues.proxyNamespace + "." + rawValue }

    public var host: DesktopKey<String> { DesktopKey(namespace, "host") }

    public var port: DesktopKey<Int32> { DesktopKey(namespace, "port") }
}
