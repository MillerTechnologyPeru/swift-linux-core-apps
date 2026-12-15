//
//  OwnAccountClient.swift
//  CoreApps
//

import Foundation

/// Changes the account of whoever runs Settings, without an accounts
/// service: their password, name and phone number, through
/// `core-apps-account`, which pkexec runs as root.
public struct OwnAccountClient: Sendable {

    /// Where CMake installs it.
    static let helpers = ["/usr/libexec/core-apps-account", "/usr/local/libexec/core-apps-account"]

    /// What's run, with the change's name after it.
    let command: [String]

    init(command: [String]) {
        self.command = command
    }

    /// The one installed, or `nil` where accounts can't be changed this way.
    public static func installed() -> OwnAccountClient? {
        let files = FileManager.default
        guard files.isExecutableFile(atPath: "/usr/bin/pkexec"),
              let helper = helpers.first(where: files.isExecutableFile)
        else { return nil }
        return OwnAccountClient(command: ["/usr/bin/pkexec", helper])
    }

    /// Sets the password, for someone who knows the one they have.
    public func setPassword(_ password: String, current: String) async throws {
        // Each is a line.
        guard !current.contains(where: \.isNewline) else { throw SystemChangeFailure.refused(Self.wrongPassword) }
        let hash = await Task.detached { PasswordHash.make(password) }.value
        try await run("password", lines: [current, hash])
    }

    public func setDetails(fullName: String, phoneNumber: String) async throws {
        try await run("details", lines: [fullName, phoneNumber])
    }

    static let wrongPassword = "That isn't your current password."

    private func run(_ change: String, lines: [String]) async throws {
        #if os(Linux) || os(macOS)
        let command = command + [change]
        let input = Data((lines.joined(separator: "\n") + "\n").utf8)
        let (status, reason): (Int32, String) = await Task.detached {
            let process = Process(), standardInput = Pipe(), standardError = Pipe()
            process.executableURL = URL(fileURLWithPath: command[0])
            process.arguments = Array(command.dropFirst())
            // pkexec runs nothing for a shell that isn't in /etc/shells.
            process.environment = ["PATH": "/usr/bin:/bin", "SHELL": "/bin/sh"]
            process.standardInput = standardInput
            process.standardOutput = FileHandle.nullDevice
            process.standardError = standardError
            // Before it runs, so it can't leave with nobody to read this: the
            // pipe holds that much.
            try? standardInput.fileHandleForWriting.write(contentsOf: input)
            try? standardInput.fileHandleForWriting.close()
            do {
                try process.run()
            } catch {
                return (-1, "")
            }
            let text = standardError.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: text, as: UTF8.self))
        }.value
        switch status {
        case 0: return
        case 3: throw SystemChangeFailure.refused(Self.wrongPassword)
        // pkexec's own: it was dismissed, or isn't allowed.
        case 126, 127: throw SystemChangeFailure.notAllowed
        default:
            let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
            throw reason.isEmpty ? SystemChangeFailure.unavailable : .refused(reason)
        }
        #else
        throw SystemChangeFailure.unavailable
        #endif
    }
}
