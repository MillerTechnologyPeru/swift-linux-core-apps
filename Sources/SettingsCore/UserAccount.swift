//
//  UserAccount.swift
//  CoreApps
//

import FilesCore
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// Someone who can log in to the computer.
public struct UserAccount: Hashable, Sendable, Identifiable {

    /// The number the system knows them by.
    public var id: UInt32

    /// The name they log in with.
    public var name: String

    /// Their own name, which may be empty.
    public var fullName: String

    /// Their phone number, which may be empty. Only known for whoever's
    /// asking.
    public var phoneNumber: String

    /// Whether they may change what everyone shares.
    public var isAdministrator: Bool

    /// The picture's file, if there's one.
    public var picture: URL?

    /// Whether they have a password, or choose one as they next log in.
    public var password: Password

    public enum Password: Int32, Hashable, Sendable {
        case set = 0
        case chosenAtLogin = 1
        /// They log in without one.
        case none = 2
    }

    public init(
        id: UInt32, name: String, fullName: String = "", phoneNumber: String = "", isAdministrator: Bool = false,
        picture: URL? = nil, password: Password = .set
    ) {
        self.id = id
        self.name = name
        self.fullName = fullName
        self.phoneNumber = phoneNumber
        self.isAdministrator = isAdministrator
        self.picture = picture
        self.password = password
    }

    public var title: String {
        fullName.isEmpty ? name : fullName
    }

    /// What's under their name.
    public var detail: String {
        let kind = isAdministrator ? "Administrator" : "Standard"
        return (fullName.isEmpty ? "" : name + " · ") + kind
    }
}

// MARK: - Names

public extension UserAccount {

    /// The longest name the system's tools take.
    static let longestName = 32

    /// A name to log in with, made of someone's own: "Zoë van Dyk" is
    /// "zoe". One that's taken has a number after it. Empty when there's
    /// nothing in it to make one of.
    static func suggestedName(for fullName: String, taken: Set<String> = []) -> String {
        let plain = fullName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        let first = plain.split(whereSeparator: \.isWhitespace).first ?? ""
        var name = String(first.unicodeScalars.filter { isLetter($0) || isDigit($0) }.map(Character.init))
        while let start = name.unicodeScalars.first, !isLetter(start) {
            name.removeFirst()
        }
        name = String(name.prefix(longestName - 3))
        guard !name.isEmpty, taken.contains(name) else { return name }
        return (2...999).lazy.map { name + "\($0)" }.first { !taken.contains($0) } ?? name
    }

    /// Why a name can't be logged in with, or `nil` when it can.
    static func problem(withName name: String, taken: Set<String> = []) -> String? {
        guard let first = name.unicodeScalars.first else {
            return "Choose a name to log in with."
        }
        if name.unicodeScalars.count > longestName {
            return "A login name has at most \(longestName) characters."
        }
        if !isLetter(first) {
            return "A login name starts with a letter from a to z."
        }
        if !name.unicodeScalars.allSatisfy({ isLetter($0) || isDigit($0) || $0 == "-" || $0 == "_" }) {
            return "A login name has only letters from a to z, digits, - and _."
        }
        return taken.contains(name) ? "Someone has that login name." : nil
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool { ("a"..."z").contains(scalar) }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool { ("0"..."9").contains(scalar) }

    /// Why a password won't do, or `nil` when it will.
    static func problem(withPassword password: String, again: String) -> String? {
        if password.count < 6 {
            return "A password has at least 6 characters."
        }
        if password.unicodeScalars.contains(where: { $0.value < 32 }) {
            return "A password can't have tabs or line breaks."
        }
        return password == again ? nil : "The passwords aren't the same."
    }

    /// Why someone's own name can't be kept, or `nil` when it can.
    static func problem(withFullName name: String) -> String? {
        if name.utf8.count > 128 {
            return "That name is too long."
        }
        if name.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || $0 == ":" || $0 == "," }) {
            return "A name can't have commas or colons."
        }
        return nil
    }

    /// Why a phone number won't do, or `nil` when it will. None is fine.
    static func problem(withPhoneNumber number: String) -> String? {
        guard !number.isEmpty else { return nil }
        if number.count > 32 {
            return "That number is too long."
        }
        if !number.unicodeScalars.allSatisfy({ isDigit($0) || " +-().*#/x".unicodeScalars.contains($0) }) {
            return "A phone number has only digits, spaces and + - ( ) . / * # x."
        }
        return number.unicodeScalars.contains(where: isDigit) ? nil : "A phone number has digits."
    }
}

// MARK: - The password file

public extension UserAccount {

    /// The names in a password file, which no one else can have.
    static func names(passwd: String) -> Set<String> {
        Set(passwd.split(whereSeparator: \.isNewline).compactMap { $0.split(separator: ":").first.map(String.init) })
    }

    static var namesTaken: Set<String> {
        names(passwd: (try? String(contentsOfFile: "/etc/passwd", encoding: .utf8)) ?? "")
    }

    /// Whoever runs this, from what every system has.
    static func current() -> UserAccount {
        let details = getpwuid(getuid()).flatMap { $0.pointee.pw_gecos }.map { Self.details(comment: String(cString: $0)) }
        let groups = (try? String(contentsOfFile: "/etc/group", encoding: .utf8)) ?? ""
        let name = NSUserName()
        let full = details?.fullName ?? ""
        return UserAccount(
            id: getuid(), name: name, fullName: full == name ? "" : full, phoneNumber: details?.phoneNumber ?? "",
            isAdministrator: isAdministrator(name, groups: groups)
        )
    }

    /// What's in the comment an account has: the name, the room, the work
    /// and home phones, with a comma between each. The home phone's the
    /// number, as it is for `core-apps-account`.
    static func details(comment: String) -> (fullName: String, phoneNumber: String) {
        let fields = comment.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        func field(_ index: Int) -> String { index < fields.count ? fields[index] : "" }
        return (field(0), field(3))
    }

    /// Whether someone's in a group whose members may change the system.
    static func isAdministrator(_ name: String, groups: String) -> Bool {
        groups.split(whereSeparator: \.isNewline).contains { line in
            let fields = line.split(separator: ":", omittingEmptySubsequences: false)
            return fields.count >= 4 && ["wheel", "sudo", "admin"].contains(String(fields[0]))
                && fields[3].split(separator: ",").contains { $0 == name }
        }
    }
}

// MARK: - Pictures

/// The picture someone has beside their name: square, and a PNG, which the
/// login screen can draw.
public enum AccountPicture {

    /// The longest file the accounts service takes.
    static let largest = 1 << 20

    /// The picture made of a file, or `nil` for one that can't be one.
    public static func make(from file: URL) -> Data? {
        switch Picture(contentsOf: file) {
        case let .png(data):
            return data.count < largest ? data : nil
        case let .jpeg(image):
            return png(image)
        case nil:
            return nil
        }
    }

    /// The middle of a picture as a PNG of at most 256 pixels.
    static func png(_ image: JPEGImage) -> Data {
        let image = image.fitting(max(256 * max(image.width, image.height) / max(min(image.width, image.height), 1), 256))
        let side = min(image.width, image.height)
        let left = (image.width - side) / 2, top = (image.height - side) / 2
        var rows: [UInt8] = []
        rows.reserveCapacity(side * (side * 3 + 1))
        image.pixels.withUnsafeBytes { (pixels: UnsafeRawBufferPointer) in
            for y in 0..<side {
                // Each row says first how it's filtered: not at all.
                rows.append(0)
                for x in 0..<side {
                    let start = ((top + y) * image.width + left + x) * 4
                    rows += [pixels[start], pixels[start + 1], pixels[start + 2]]
                }
            }
        }
        func number(_ value: Int) -> [UInt8] {
            [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
        }
        var file = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        func add(_ kind: String, _ body: [UInt8]) {
            let content = Array(kind.utf8) + body
            file += number(body.count) + content + number(Int(crc(content)))
        }
        add("IHDR", number(side) + number(side) + [8, 2, 0, 0, 0])
        // zlib's wrapping, around blocks that aren't compressed.
        var stream: [UInt8] = [0x78, 0x01]
        for start in stride(from: 0, to: rows.count, by: 65535) {
            let block = rows[start..<min(start + 65535, rows.count)]
            let count = UInt16(block.count)
            stream.append(start + 65535 >= rows.count ? 1 : 0)
            stream += [count, ~count].flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] }
            stream += block
        }
        var (a, b) = (1, 0)
        for byte in rows {
            a = (a + Int(byte)) % 65521
            b = (b + a) % 65521
        }
        add("IDAT", stream + number(b << 16 | a))
        add("IEND", [])
        return file
    }

    private static func crc(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(0xFFFF_FFFF) { crc, byte in
            (0..<8).reduce(crc ^ UInt32(byte)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
        }
    }
}
