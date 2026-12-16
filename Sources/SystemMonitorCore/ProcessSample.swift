//
//  ProcessSample.swift
//  CoreApps
//

import Foundation

/// A program running, as the kernel describes it.
public struct ProcessSample: Equatable, Sendable, Identifiable {

    /// What tells a process from a later one given the same number.
    public struct ID: Hashable, Sendable {

        public var number: Int32

        /// When it started, in the kernel's ticks since the computer did.
        public var start: UInt64

        public init(number: Int32, start: UInt64) {
            self.number = number
            self.start = start
        }
    }

    public var id: ID

    public var parent: Int32

    public var name: String

    /// The program and what it was started with; empty for the kernel's
    /// own.
    public var command: [String]

    /// The user it runs as.
    public var user: UInt32

    public var state: ProcessState

    /// The processor's time it has had, in the kernel's ticks.
    public var ticks: UInt64

    /// The memory it has, in bytes, with what it shares with others.
    public var memory: Int64

    public var threads: Int

    public init(
        id: ID, parent: Int32 = 1, name: String, command: [String] = [], user: UInt32 = 0,
        state: ProcessState = .sleeping, ticks: UInt64 = 0, memory: Int64 = 0, threads: Int = 1
    ) {
        self.id = id
        self.parent = parent
        self.name = name
        self.command = command
        self.user = user
        self.state = state
        self.ticks = ticks
        self.memory = memory
        self.threads = threads
    }
}

public enum ProcessState: String, Sendable {
    case running = "R"
    case sleeping = "S"
    case waiting = "D"
    case stopped = "T"
    case traced = "t"
    case ended = "Z"
    case idle = "I"
    case unknown = "?"

    public var title: String {
        switch self {
        case .running: "Running"
        case .sleeping, .idle: "Waiting for something to do"
        case .waiting: "Waiting for a disk"
        case .stopped, .traced: "Stopped"
        case .ended: "Ended"
        case .unknown: "Unknown"
        }
    }
}

extension ProcFiles {

    /// Every process there is. One that ends while it's read is left out.
    public func processes() -> [ProcessSample] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url("proc").path)) ?? []
        return names.compactMap { Int32($0) }.compactMap(process)
    }

    /// The process with a number.
    public func process(_ number: Int32) -> ProcessSample? {
        guard let stat = text("proc/\(number)/stat"), var process = Self.process(stat: stat) else { return nil }
        Self.add(status: text("proc/\(number)/status") ?? "", to: &process)
        let command = text("proc/\(number)/cmdline") ?? ""
        process.command = command.split(separator: "\0").map(String.init)
        process.name = Self.name(process.name, command: process.command)
        return process
    }

    /// Reads `/proc/<number>/stat`. The name is in parentheses and may have
    /// spaces and parentheses of its own, so it ends at the last.
    static func process(stat: String) -> ProcessSample? {
        guard let open = stat.firstIndex(of: "("), let close = stat.lastIndex(of: ")"), open < close,
              let number = Int32(stat[..<open].trimmingCharacters(in: .whitespaces)) else { return nil }
        let fields = stat[stat.index(after: close)...].split(separator: " ")
        guard fields.count >= 20, let parent = Int32(fields[1]), let user = UInt64(fields[11]), let system = UInt64(fields[12]),
              let threads = Int(fields[17]), let start = UInt64(fields[19]) else { return nil }
        return ProcessSample(
            id: ProcessSample.ID(number: number, start: start),
            parent: parent,
            name: String(stat[stat.index(after: open)..<close]),
            state: ProcessState(rawValue: String(fields[0])) ?? .unknown,
            ticks: user &+ system,
            threads: threads
        )
    }

    /// Reads the user and the memory in `/proc/<number>/status`.
    static func add(status: String, to process: inout ProcessSample) {
        for line in status.split(separator: "\n") {
            let fields = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
            if line.hasPrefix("Uid:"), fields.count > 2 {
                // The one it acts as, after the one it was started by.
                process.user = UInt32(fields[2]) ?? process.user
            } else if line.hasPrefix("VmRSS:"), fields.count > 1 {
                process.memory = (Int64(fields[1]) ?? 0) * 1024
            }
        }
    }

    /// The whole of a name the kernel cut to 15 bytes, from the program's.
    static func name(_ short: String, command: [String]) -> String {
        guard short.utf8.count >= 15, let program = command.first?.split(separator: "/").last else { return short }
        return program.hasPrefix(short) ? String(program) : short
    }
}
