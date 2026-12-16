//
//  ComputerDescription.swift
//  CoreApps
//

import Foundation
import HardwareKit
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// What About says of the computer: its system, model, processor,
/// memory, kernel and storage, as Linux tells them.
public struct ComputerDescription: Hashable, Sendable {

    /// The system's name and version, from os-release.
    public var system: String?

    /// The system's build, from os-release.
    public var build: String?

    /// The hardware's model, as people write it.
    public var model: String?

    public var processor: Processor?

    /// The memory the kernel has, in bytes.
    public var memory: UInt64?

    /// The kernel's release.
    public var kernel: String?

    public var volumes: [Volume]

    public init(system: String? = nil, build: String? = nil, model: String? = nil, processor: Processor? = nil, memory: UInt64? = nil, kernel: String? = nil, volumes: [Volume] = []) {
        self.system = system
        self.build = build
        self.model = model
        self.processor = processor
        self.memory = memory
        self.kernel = kernel
        self.volumes = volumes
    }

    public typealias Processor = ProcessorInformation

    /// A file system and its space, in bytes.
    public struct Volume: Hashable, Sendable {

        public var title: String

        public var path: String

        public var total: UInt64

        public var free: UInt64

        public init(title: String, path: String, total: UInt64, free: UInt64) {
            self.title = title
            self.path = path
            self.total = total
            self.free = free
        }

        /// "12.3 GB free of 58 GB".
        public var description: String {
            "\(ComputerDescription.format(bytes: free)) free of \(ComputerDescription.format(bytes: total))"
        }
    }

    // MARK: Reading

    /// The computer as it is, read from the files Linux keeps under `root`.
    public static func read(root: URL = URL(fileURLWithPath: "/")) -> ComputerDescription {
        func text(_ path: String) -> String? {
            guard let data = try? Data(contentsOf: root.appendingPathComponent(path)) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        var description = ComputerDescription()
        let release = osRelease(text("etc/os-release") ?? text("usr/lib/os-release") ?? "")
        description.system = system(release)
        description.build = release["BUILD_ID"].flatMap { $0.isEmpty ? nil : $0 }
        let computer = SystemInformation.read(root: root)
        description.model = computer.model
        description.processor = computer.processor
        description.memory = computer.memory
        description.kernel = kernelRelease()
        description.volumes = volumes([("System", root.path), ("Data", root.appendingPathComponent("data").path)])
        return description
    }

    // MARK: os-release

    /// os-release's variables, their values unquoted.
    static func osRelease(_ text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(separator: "\n") {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<equals])
            values[key] = unquote(String(line[line.index(after: equals)...]))
        }
        return values
    }

    /// A shell value: in double or single quotes, or bare, with
    /// backslashes escaping what follows them outside single quotes.
    static func unquote(_ value: String) -> String {
        var result = ""
        var quote: Character?
        var escaped = false
        for character in value {
            if escaped {
                result.append(character)
                escaped = false
            } else if character == "\\", quote != "'" {
                escaped = true
            } else if let open = quote {
                if character == open {
                    quote = nil
                } else {
                    result.append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
            } else {
                result.append(character)
            }
        }
        return result
    }

    /// PRETTY_NAME, or NAME and its version.
    static func system(_ release: [String: String]) -> String? {
        if let pretty = release["PRETTY_NAME"], !pretty.isEmpty {
            return pretty
        }
        guard let name = release["NAME"], !name.isEmpty else { return nil }
        if let version = release["VERSION"] ?? release["VERSION_ID"], !version.isEmpty {
            return "\(name) \(version)"
        }
        return name
    }

    // MARK: Sizes

    /// Memory as it's sold: the kernel has a little less than what's
    /// installed, as firmware and graphics keep some, so it's rounded up
    /// to a whole gigabyte (or megabyte, under one), and on to the power of
    /// two above when that's near. 7.6 GiB is "8 GB", 11.5 "12 GB".
    public static func format(memory bytes: UInt64) -> String {
        let gigabyte: UInt64 = 1 << 30, megabyte: UInt64 = 1 << 20
        let (unit, name): (UInt64, String) = bytes >= gigabyte - gigabyte / 8 ? (gigabyte, "GB") : (megabyte, "MB")
        var amount = (bytes + unit - 1) / unit
        var power: UInt64 = 1
        while power < amount {
            power <<= 1
        }
        if power * 8 <= amount * 9 {
            amount = power
        }
        return "\(amount) \(name)"
    }

    /// A size in decimal units, as storage is: "58 GB", "12.3 GB".
    public static func format(bytes: UInt64) -> String {
        let units = ["bytes", "KB", "MB", "GB", "TB", "PB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1000, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        if unit == 0 {
            return "\(bytes) bytes"
        }
        let tenths = (value * 10).rounded() / 10
        if tenths >= 100 || tenths == tenths.rounded() {
            return "\(Int(value.rounded())) \(units[unit])"
        }
        return "\(tenths) \(units[unit])"
    }

    // MARK: Kernel and storage

    static func kernelRelease() -> String? {
        var names = utsname()
        guard uname(&names) == 0 else { return nil }
        let release = withUnsafeBytes(of: &names.release) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return release.isEmpty ? nil : release
    }

    /// The file systems at the paths given that are there, each once: a
    /// path on the same file system as one before it is left out.
    static func volumes(_ paths: [(title: String, path: String)]) -> [Volume] {
        var volumes: [Volume] = []
        var devices = Set<UInt64>()
        for (title, path) in paths {
            var status = stat()
            var space = statvfs()
            guard stat(path, &status) == 0, statvfs(path, &space) == 0 else { continue }
            guard devices.insert(UInt64(bitPattern: Int64(status.st_dev))).inserted else { continue }
            let block = UInt64(space.f_frsize)
            volumes.append(Volume(
                title: title,
                path: path,
                total: UInt64(space.f_blocks) * block,
                free: UInt64(space.f_bavail) * block
            ))
        }
        return volumes
    }
}

public extension ProcessorInformation {

    /// "Intel Core i3-1215U, 8 cores".
    var description: String {
        let count = cores == 1 ? "1 core" : "\(cores) cores"
        guard let name else { return count }
        return cores > 0 ? "\(name), \(count)" : name
    }
}
