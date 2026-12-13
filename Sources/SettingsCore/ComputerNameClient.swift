//
//  ComputerNameClient.swift
//  CoreApps
//

import Foundation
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

/// Renames the computer: what Settings asks to do it, in one place so
/// another way can stand in for it.
public protocol ComputerRenamer: Sendable {

    /// Gives the computer `name`, which is already known to be valid.
    func rename(to name: String) async throws
}

/// The computer's name for people, "IdeaPad 1 14IAU7" or "My Laptop",
/// which Bluetooth devices see and the hostname is made from: read, and
/// changed.
///
/// The system keeps the name in `/run/computer-name`, and renames itself
/// through `set-computer-name`, which also sets the hostname and the
/// Bluetooth adapter's name.
public final class ComputerNameClient: Sendable {

    /// The longest name the system takes.
    public static let maximumLength = 63

    public static let nameFile = URL(fileURLWithPath: "/run/computer-name")

    let nameFile: URL

    let renamer: any ComputerRenamer

    public init(nameFile: URL = ComputerNameClient.nameFile, renamer: any ComputerRenamer = HelperRenamer()) {
        self.nameFile = nameFile
        self.renamer = renamer
    }

    /// Whether the computer can be renamed here.
    public var canRename: Bool {
        (renamer as? HelperRenamer)?.isInstalled ?? true
    }

    // MARK: Reading

    /// The name now: the system's, or the hostname when it keeps none.
    public func read() -> String {
        Self.read(nameFile) ?? Self.hostname() ?? ""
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

/// Renaming through the system's helper, which the desktop's user may run
/// through `sudo` without a password.
public struct HelperRenamer: ComputerRenamer {

    /// Why the helper didn't rename the computer.
    public enum Failure: Error, Hashable, Sendable, CustomStringConvertible {

        /// It couldn't be started.
        case notRun

        /// It ran and refused, saying why.
        case refused(status: Int32, message: String)

        public var description: String {
            switch self {
            case .notRun:
                return "The renaming helper couldn't be run."
            case let .refused(status, message):
                return message.isEmpty ? "The renaming helper failed with status \(status)." : message
            }
        }
    }

    /// The program and arguments run, the name after them.
    public let command: [String]

    public init(command: [String] = ["/usr/bin/sudo", "-n", "/usr/bin/set-computer-name"]) {
        self.command = command
    }

    /// Whether the helper is there to run.
    public var isInstalled: Bool {
        command.allSatisfy { !$0.hasPrefix("/") || FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func rename(to name: String) async throws {
        #if os(Linux) || os(macOS)
        let command = command
        // The name is one argument; no shell sees it.
        let result: Result<Void, Failure> = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Self.run(command + [name]))
            }
        }
        try result.get()
        #else
        throw Failure.notRun
        #endif
    }

    #if os(Linux) || os(macOS)
    private static func run(_ arguments: [String]) -> Result<Void, Failure> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: arguments[0])
        process.arguments = Array(arguments.dropFirst())
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return .failure(.notRun)
        }
        let message = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            return .failure(.refused(
                status: process.terminationStatus,
                message: String(decoding: message, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        return .success(())
    }
    #endif
}
