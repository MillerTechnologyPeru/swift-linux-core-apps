//
//  ComputerNameClient.swift
//  CoreApps
//

import Foundation
#if canImport(DBus)
import DBus
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// Why a name can't be the computer's.
public enum ComputerNameProblem: Error, Hashable, Sendable, CustomStringConvertible {

    case empty

    case tooLong

    case controlCharacter

    public var description: String {
        switch self {
        case .empty:
            "The name can't be empty."
        case .tooLong:
            "The name can be at most \(ComputerNameClient.maximumLength) characters long."
        case .controlCharacter:
            "The name can't have tabs, line breaks or other control characters."
        }
    }
}

/// Where the computer's name is kept and changed: what Settings asks to
/// rename it, in one place so another way can stand in for it.
public protocol ComputerRenamer: Sendable {

    /// Whether the computer can be renamed now.
    func isAvailable() async -> Bool

    /// The name it has given the computer, if any.
    func name() async -> String?

    /// Gives the computer `name`, which is already known to be valid.
    func rename(to name: String) async throws
}

/// Why the computer wasn't renamed.
public enum ComputerRenameFailure: Error, Hashable, Sendable, CustomStringConvertible {

    /// There's no system bus to ask.
    case noBus

    /// The service refused, with its D-Bus error's name and message.
    case refused(name: String, message: String)

    public var description: String {
        switch self {
        case .noBus:
            "There's no system bus, so the computer can't be renamed."
        case let .refused(name, message):
            message.isEmpty ? name : "\(name): \(message)"
        }
    }
}

/// The computer's name for people, "IdeaPad 1 14IAU7" or "My Laptop",
/// which Bluetooth devices see and the hostname is made from: read, and
/// changed.
///
/// systemd's hostname1 on the system bus keeps the name, as its pretty
/// hostname, and renames the computer. Until it's renamed the name is the
/// one the system gave it at boot, from the hardware's model, in
/// `/run/computer-name`, which a rename doesn't change.
public final class ComputerNameClient: Sendable {

    /// The longest name taken.
    public static let maximumLength = 63

    public static let nameFile = URL(fileURLWithPath: "/run/computer-name")

    let nameFile: URL

    let renamer: any ComputerRenamer

    public init(nameFile: URL = ComputerNameClient.nameFile, renamer: any ComputerRenamer = HostnameRenamer()) {
        self.nameFile = nameFile
        self.renamer = renamer
    }

    /// Whether the computer can be renamed here.
    public func canRename() async -> Bool {
        await renamer.isAvailable()
    }

    // MARK: Reading

    /// The name now: the one it was renamed to, or the one the system gave
    /// it at boot, or else its hostname.
    public func read() async -> String {
        if let name = await renamer.name(), !name.isEmpty {
            return name
        }
        return Self.read(nameFile) ?? Self.hostname() ?? ""
    }

    /// A name file's first line, without the blanks around it; `nil` when
    /// there's no file or nothing in it.
    static func read(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return firstLine(of: String(decoding: data, as: UTF8.self))
    }

    static func firstLine(of text: String) -> String? {
        let line = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let name = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// The kernel's hostname.
    public static func hostname() -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        guard gethostname(&buffer, buffer.count - 1) == 0 else { return nil }
        let name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return name.isEmpty ? nil : name
    }

    /// The hostname made of a name, as the system makes it at boot:
    /// lowercase ASCII letters and digits, each run of anything else one
    /// hyphen, none at either end, and at most 63 characters. "Someone’s
    /// Laptop" is "someone-s-laptop". Empty for a name with no ASCII
    /// letters or digits.
    public static func hostname(for name: String) -> String {
        var hostname = ""
        for byte in name.utf8 {
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "0") ... UInt8(ascii: "9"):
                hostname.unicodeScalars.append(Unicode.Scalar(byte))
            case UInt8(ascii: "A") ... UInt8(ascii: "Z"):
                hostname.unicodeScalars.append(Unicode.Scalar(byte + 32))
            default:
                if !hostname.hasSuffix("-") {
                    hostname.append("-")
                }
            }
        }
        var trimmed = Substring(hostname)
        while trimmed.hasPrefix("-") {
            trimmed = trimmed.dropFirst()
        }
        trimmed = trimmed.prefix(63)
        while trimmed.hasSuffix("-") {
            trimmed = trimmed.dropLast()
        }
        return String(trimmed)
    }

    // MARK: Renaming

    /// What's wrong with a name, if anything. It's checked as typed, so
    /// trim it first.
    public static func problem(with name: String) -> ComputerNameProblem? {
        if name.isEmpty {
            return .empty
        }
        if name.count > maximumLength {
            return .tooLong
        }
        if name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            return .controlCharacter
        }
        return nil
    }

    /// Renames the computer, once the name is known to be one it takes.
    public func rename(to name: String) async throws {
        if let problem = Self.problem(with: name) {
            throw problem
        }
        try await renamer.rename(to: name)
    }
}

/// Renaming through hostname1 on the system bus: the name is its pretty
/// hostname, and the hostname, static and transient, is made of it.
/// polkit lets the desktop's user do it without being asked.
public struct HostnameRenamer: ComputerRenamer {

    /// The bus to use; the system bus when `nil`.
    public let address: String?

    public init(address: String? = nil) {
        self.address = address
    }

    #if canImport(DBus)

    public func isAvailable() async -> Bool {
        (try? await withConnection { try await $0.nameHasOwner(SystemBus.hostnameName) }) ?? false
    }

    public func name() async -> String? {
        try? await withConnection { connection in
            try await connection.getProperty(
                destination: SystemBus.hostnameName,
                path: SystemBus.hostnamePath,
                interface: SystemBus.hostnameInterface,
                name: "PrettyHostname"
            ).stringValue
        }
    }

    public func rename(to name: String) async throws {
        try await withConnection { connection in
            do {
                try await Self.set("SetPrettyHostname", name, on: connection)
                // A name of only symbols, or in another script, makes no
                // hostname; the hostname stays as it is.
                let hostname = ComputerNameClient.hostname(for: name)
                if !hostname.isEmpty {
                    try await Self.set("SetStaticHostname", hostname, on: connection)
                    try await Self.set("SetHostname", hostname, on: connection)
                }
            } catch let error as DBusError {
                throw ComputerRenameFailure.refused(name: error.name.rawValue, message: error.message)
            }
        }
    }

    /// Calls one of hostname1's setters, without asking for a password.
    private static func set(_ method: String, _ value: String, on connection: DBusConnection) async throws {
        try await connection.callMethod(
            destination: SystemBus.hostnameName,
            path: SystemBus.hostnamePath,
            interface: SystemBus.hostnameInterface,
            method: DBusMember(rawValue: method)!,
            arguments: [.string(value), .boolean(false)]
        )
    }

    private func withConnection<T>(_ body: (DBusConnection) async throws -> T) async throws -> T {
        let connection: DBusConnection
        do {
            connection = try await SystemBusConnection.connect(address: address)
        } catch {
            throw ComputerRenameFailure.noBus
        }
        do {
            let result = try await body(connection)
            await connection.close()
            return result
        } catch {
            await connection.close()
            throw error
        }
    }

    #else

    /// This platform has no D-Bus, so there's nothing to ask.
    public func isAvailable() async -> Bool {
        false
    }

    public func name() async -> String? {
        nil
    }

    public func rename(to name: String) async throws {
        throw ComputerRenameFailure.noBus
    }

    #endif
}
