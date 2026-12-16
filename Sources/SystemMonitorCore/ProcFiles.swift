//
//  ProcFiles.swift
//  CoreApps
//

import Foundation

/// Reads what the kernel says of the computer in `/proc` and `/sys`.
public struct ProcFiles: Sendable {

    /// Where `proc` and `sys` are: another folder for tests.
    public let root: URL

    public init(root: URL = URL(fileURLWithPath: "/", isDirectory: true)) {
        self.root = root
    }

    /// Whether the system has the files: only Linux does.
    public var isSupported: Bool {
        FileManager.default.fileExists(atPath: url("proc/stat").path)
    }

    func url(_ path: String) -> URL {
        root.appendingPathComponent(path)
    }

    /// A file's text. The kernel writes these as they're read, so their
    /// sizes say nothing.
    func text(_ path: String) -> String? {
        guard let file = try? FileHandle(forReadingFrom: url(path)) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.readToEnd() else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// What's been counted up to now, or `nil` where nothing is.
    ///
    /// - Parameter time: Now, on a steady clock.
    public func sample(at time: Double) -> SystemSample? {
        guard let stat = text("proc/stat") else { return nil }
        let (processor, cores) = Self.processors(stat)
        return SystemSample(
            time: time,
            processor: processor,
            cores: cores,
            memory: Self.memory(text("proc/meminfo") ?? ""),
            disk: Self.disks(text("proc/diskstats") ?? "", isWhole: isWholeDisk),
            network: Self.network(text("proc/net/dev") ?? "", isDevice: isNetworkDevice)
        )
    }

    // MARK: Devices

    /// Whether a name is a disk's: a partition's bytes are the disk's too,
    /// and so are those of what's made of disks or of memory.
    private func isWholeDisk(_ name: String) -> Bool {
        let made = ["loop", "ram", "zram", "dm-", "md"]
        guard !made.contains(where: name.hasPrefix) else { return false }
        return FileManager.default.fileExists(atPath: url("sys/block/" + name).path)
    }

    /// Whether a name is hardware's, rather than a bridge's or a tunnel's,
    /// whose bytes go through hardware too.
    private func isNetworkDevice(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: url("sys/class/net/\(name)/device").path)
    }

    // MARK: Reading

    /// The times in `/proc/stat`: user, nice, system, idle, waiting for a
    /// disk, interrupts twice, and stolen by a host. The time given to
    /// guests after them is in the first two already.
    static func processors(_ text: String) -> (ProcessorTime, [Int: ProcessorTime]) {
        var whole = ProcessorTime()
        var cores: [Int: ProcessorTime] = [:]
        for line in text.split(separator: "\n") where line.hasPrefix("cpu") {
            let fields = line.split(separator: " ")
            let times = fields.dropFirst().prefix(8).map { UInt64($0) ?? 0 }
            guard times.count >= 4 else { continue }
            let total = times.reduce(0, &+)
            let idle = times[3] &+ (times.count > 4 ? times[4] : 0)
            let time = ProcessorTime(busy: total &- idle, total: total)
            if fields[0] == "cpu" {
                whole = time
            } else if let number = Int(fields[0].dropFirst(3)) {
                cores[number] = time
            }
        }
        return (whole, cores)
    }

    static func memory(_ text: String) -> MemoryUse {
        var values: [Substring: Int64] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let value = parts[1].split(separator: " ").first.flatMap({ Int64($0) }) else { continue }
            values[parts[0]] = value * 1024
        }
        func value(_ name: Substring) -> Int64 { values[name] ?? 0 }
        return MemoryUse(
            total: value("MemTotal"),
            // Kernels from before 3.14 don't work it out.
            available: values["MemAvailable"] ?? value("MemFree") + value("Buffers") + value("Cached"),
            swapTotal: value("SwapTotal"),
            swapFree: value("SwapFree")
        )
    }

    /// The sectors read and written, which are 512 bytes whatever the
    /// disk's own are.
    static func disks(_ text: String, isWhole: (String) -> Bool) -> Traffic {
        var traffic = Traffic()
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count >= 10, let read = UInt64(fields[5]), let written = UInt64(fields[9]) else { continue }
            let name = String(fields[2])
            guard isWhole(name) else { continue }
            traffic.devices[name] = Traffic.Count(incoming: read &* 512, outgoing: written &* 512)
        }
        return traffic
    }

    /// The bytes of the network's hardware, or of all but the computer's
    /// own loop where there's none, as in a container.
    static func network(_ text: String, isDevice: (String) -> Bool) -> Traffic {
        var all = Traffic()
        for line in text.split(separator: "\n") {
            // A large count may touch the colon.
            guard let colon = line.lastIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let fields = line[line.index(after: colon)...].split(separator: " ")
            guard name != "lo", fields.count >= 9, let received = UInt64(fields[0]), let sent = UInt64(fields[8]) else { continue }
            all.devices[name] = Traffic.Count(incoming: received, outgoing: sent)
        }
        let hardware = all.devices.filter { isDevice($0.key) }
        return hardware.isEmpty ? all : Traffic(devices: hardware)
    }
}
