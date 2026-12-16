//
//  ProcessControl.swift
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

/// Ends processes: the user's own, and never the monitor itself.
public struct ProcessControl: Sendable {

    public enum Failure: Error, Equatable, LocalizedError {
        /// It ended, and its number may be another's by now.
        case gone
        case notYours
        case isMonitor
        case refused(Int32)

        public var errorDescription: String? {
            switch self {
            case .gone: "It has already ended."
            case .notYours: "It isn't yours to end."
            case .isMonitor: "System Monitor can't end itself."
            case let .refused(code): String(cString: strerror(code))
            }
        }
    }

    private let files: ProcFiles

    /// The user whose processes may be ended.
    public let user: UInt32

    private let monitor: Int32

    /// Sends a signal, and gives what the system says is wrong, or 0.
    private let send: @Sendable (Int32, Int32) -> Int32

    public init(
        files: ProcFiles = ProcFiles(), user: UInt32 = getuid(), monitor: Int32 = getpid(),
        send: @escaping @Sendable (Int32, Int32) -> Int32 = { kill($0, $1) == 0 ? 0 : errno }
    ) {
        self.files = files
        self.user = user
        self.monitor = monitor
        self.send = send
    }

    public func canEnd(_ process: ProcessSample) -> Bool {
        problem(with: process) == nil
    }

    private func problem(with process: ProcessSample) -> Failure? {
        // 0 and below are groups of processes, and 1 is the system.
        guard process.id.number > 1, process.user == user else { return .notYours }
        return process.id.number == monitor ? .isMonitor : nil
    }

    /// Asks a process to end, or ends it without asking.
    ///
    /// It's looked at again first: the number of one that ended is given to
    /// another sooner or later.
    public func end(_ process: ProcessSample, force: Bool = false) throws {
        if let problem = problem(with: process) { throw problem }
        guard let now = files.process(process.id.number), now.id == process.id else { throw Failure.gone }
        if let problem = problem(with: now) { throw problem }
        let code = send(process.id.number, force ? SIGKILL : SIGTERM)
        guard code == 0 else { throw code == ESRCH ? Failure.gone : Failure.refused(code) }
    }
}

/// What the system knows of its users and its clock.
public enum SystemFacts {

    /// The kernel's ticks in a second.
    public static let ticksPerSecond = Double(max(1, sysconf(Int32(_SC_CLK_TCK))))

    /// A user's name, or its number where it has none.
    public static func userName(_ user: UInt32) -> String {
        guard let entry = getpwuid(user), let name = entry.pointee.pw_name else { return "\(user)" }
        return String(cString: name)
    }
}
