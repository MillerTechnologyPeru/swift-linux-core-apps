//
//  ComputerDescription.swift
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

    /// The processor's name, where Linux has one, and how many it has.
    public struct Processor: Hashable, Sendable {

        public var name: String?

        public var cores: Int

        public init(name: String?, cores: Int) {
            self.name = name
            self.cores = cores
        }

        /// "Intel Core i3-1215U, 8 cores".
        public var description: String {
            let count = cores == 1 ? "1 core" : "\(cores) cores"
            guard let name else { return count }
            return cores > 0 ? "\(name), \(count)" : name
        }
    }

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
        description.model = model(
            deviceTree: text("sys/firmware/devicetree/base/model"),
            vendor: text("sys/class/dmi/id/sys_vendor"),
            productName: text("sys/class/dmi/id/product_name"),
            productVersion: text("sys/class/dmi/id/product_version")
        )
        description.processor = processor(
            cpuinfo: text("proc/cpuinfo") ?? "",
            compatible: text("sys/firmware/devicetree/base/compatible")
        )
        description.memory = memory(meminfo: text("proc/meminfo") ?? "")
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

    // MARK: Model

    /// The model from the device tree or, without one, the firmware's
    /// DMI. Lenovo keeps its machine type in the product name ("82V6") and
    /// the model in the version ("IdeaPad 1 14IAU7").
    static func model(deviceTree: String?, vendor: String?, productName: String?, productVersion: String?) -> String? {
        if let model = deviceTree.flatMap(field) {
            return model
        }
        if vendor.flatMap(field)?.uppercased() == "LENOVO", let version = productVersion.flatMap(dmiField) {
            return version
        }
        return productName.flatMap(dmiField)
    }

    /// A file's first line, without NULs and blanks.
    static func field(_ text: String) -> String? {
        let line = text.split(whereSeparator: { $0 == "\n" || $0 == "\0" }).first.map(String.init) ?? ""
        let value = line.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// What firmware leaves in DMI's fields when it has nothing to say.
    static let placeholders: Set<String> = [
        "to-be-filled-by-o-e-m", "system-product-name", "system-version", "default-string",
        "not-applicable", "none", "not-specified", "o-e-m", "unknown",
    ]

    /// A DMI field, unless it's a placeholder.
    static func dmiField(_ text: String) -> String? {
        guard let value = field(text) else { return nil }
        return placeholders.contains(slug(value)) ? nil : value
    }

    /// Lowercase letters and digits, the rest single hyphens.
    static func slug(_ text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else if !result.isEmpty, !result.hasSuffix("-") {
                result.append("-")
            }
        }
        while result.hasSuffix("-") {
            result.removeLast()
        }
        return result
    }

    // MARK: Processor

    /// The processor from `/proc/cpuinfo`: x86's model name, PowerPC's cpu,
    /// or older ARM's Hardware; or, as arm64 names none, the system on a
    /// chip the device tree is compatible with.
    static func processor(cpuinfo: String, compatible: String?) -> Processor? {
        var fields: [String: String] = [:]
        var cores = 0
        for line in cpuinfo.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if key == "processor", Int(value) != nil {
                cores += 1
            }
            if fields[key] == nil, !value.isEmpty {
                fields[key] = value
            }
        }
        var name = fields["model name"] ?? fields["cpu"] ?? fields["Hardware"]
        if name == nil, let compatible {
            name = chip(compatible)
        }
        guard name != nil || cores > 0 else { return nil }
        return Processor(name: name.map(tidy), cores: cores)
    }

    /// The last thing a device tree is compatible with, its system on a
    /// chip: "allwinner,sun50i-h700" is "Allwinner sun50i-h700".
    static func chip(_ compatible: String) -> String? {
        guard let last = compatible.split(separator: "\0").last(where: { !$0.isEmpty }) else { return nil }
        let parts = last.split(separator: ",", maxSplits: 1)
        guard parts.count == 2 else { return String(last) }
        return parts[0].prefix(1).uppercased() + parts[0].dropFirst() + " " + parts[1]
    }

    /// A processor's name without trademark signs, PowerPC's notes after a
    /// comma, or doubled spaces.
    static func tidy(_ name: String) -> String {
        var name = name
        for mark in ["(R)", "(r)", "(TM)", "(tm)", "®", "™"] {
            name = name.replacingOccurrences(of: mark, with: "")
        }
        if let comma = name.firstIndex(of: ",") {
            name = String(name[..<comma])
        }
        return name.split(separator: " ").joined(separator: " ")
    }

    // MARK: Memory

    /// MemTotal, in bytes.
    static func memory(meminfo: String) -> UInt64? {
        for line in meminfo.split(separator: "\n") where line.hasPrefix("MemTotal:") {
            let fields = line.split(separator: " ")
            guard fields.count >= 2, let kilobytes = UInt64(fields[1]) else { return nil }
            return kilobytes * 1024
        }
        return nil
    }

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
