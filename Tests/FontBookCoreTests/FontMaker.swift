import Foundation

/// Puts together the bytes of OpenType fonts with the tables a test gives,
/// so the tests need no font files. They have no outlines: they're for
/// reading, not for drawing.
enum FontMaker {

    static func uint16(_ value: Int) -> [UInt8] {
        [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }

    static func uint32(_ value: Int) -> [UInt8] {
        uint16(value >> 16 & 0xFFFF) + uint16(value & 0xFFFF)
    }

    static func fixed(_ value: Double) -> [UInt8] {
        uint32(Int(value * 65536))
    }

    /// A font with one face, whose tables are placed as if the font began
    /// at `base` of its file.
    static func font(_ tables: [(tag: String, bytes: [UInt8])], base: Int = 0) -> [UInt8] {
        var directory = uint32(0x0001_0000) + uint16(tables.count) + [UInt8](repeating: 0, count: 6)
        var body: [UInt8] = []
        let start = base + 12 + tables.count * 16
        for table in tables {
            directory += Array(table.tag.utf8) + uint32(0) + uint32(start + body.count) + uint32(table.bytes.count)
            body += table.bytes
        }
        return directory + body
    }

    /// A collection of fonts.
    static func collection(_ fonts: [[(tag: String, bytes: [UInt8])]]) -> [UInt8] {
        var header = Array("ttcf".utf8) + uint32(0x0001_0000) + uint32(fonts.count)
        var body: [UInt8] = []
        let start = 12 + fonts.count * 4
        for tables in fonts {
            header += uint32(start + body.count)
            body += font(tables, base: start + body.count)
        }
        return header + body
    }

    /// A string of a `name` table.
    struct Name {

        var id: Int
        var text: String
        /// English of the United States, unless given.
        var language = 0x0409
        /// Whether it's written for old Macs, in Mac Roman.
        var isMac = false
    }

    static func name(_ names: [Name]) -> (tag: String, bytes: [UInt8]) {
        var records: [UInt8] = []
        var strings: [UInt8] = []
        for name in names {
            let bytes = name.isMac
                ? Array(name.text.data(using: .macOSRoman)!)
                : name.text.utf16.flatMap { uint16(Int($0)) }
            records += uint16(name.isMac ? 1 : 3) + uint16(name.isMac ? 0 : 1) + uint16(name.language)
            records += uint16(name.id) + uint16(bytes.count) + uint16(strings.count)
            strings += bytes
        }
        return ("name", uint16(0) + uint16(names.count) + uint16(6 + records.count) + records + strings)
    }

    /// An `OS/2` table with what's read of it.
    static func os2(
        weight: Int = 400, type: Int = 0, familyClass: Int = 0, panose: [UInt8] = [], vendor: String = "TEST"
    ) -> (tag: String, bytes: [UInt8]) {
        var bytes = [UInt8](repeating: 0, count: 78)
        bytes.replaceSubrange(4 ..< 6, with: uint16(weight))
        bytes.replaceSubrange(8 ..< 10, with: uint16(type))
        bytes.replaceSubrange(30 ..< 32, with: uint16(familyClass))
        bytes.replaceSubrange(32 ..< 32 + panose.count, with: panose)
        bytes.replaceSubrange(58 ..< 62, with: Array(vendor.utf8))
        return ("OS/2", bytes)
    }

    /// A `post` table, without the names of glyphs.
    static func post(isFixedPitch: Bool) -> (tag: String, bytes: [UInt8]) {
        ("post", uint32(0x0003_0000) + uint32(0) + uint32(0) + uint32(isFixedPitch ? 1 : 0) + uint32(0))
    }

    /// A `cmap` table with one map of characters.
    static func cmap(platform: Int, encoding: Int, _ map: [UInt8]) -> (tag: String, bytes: [UInt8]) {
        ("cmap", uint16(0) + uint16(1) + uint16(platform) + uint16(encoding) + uint32(12) + map)
    }

    /// A map in format 4, from segments whose glyphs follow each other.
    static func segments(_ segments: [(start: Int, end: Int, delta: Int)]) -> [UInt8] {
        let all = segments + [(0xFFFF, 0xFFFF, 1)]
        var bytes = uint16(4) + uint16(16 + all.count * 8) + uint16(0) + uint16(all.count * 2)
        bytes += [UInt8](repeating: 0, count: 6)
        bytes += all.flatMap { uint16($0.end) } + uint16(0)
        bytes += all.flatMap { uint16($0.start) }
        bytes += all.flatMap { uint16($0.delta) }
        bytes += all.flatMap { _ in uint16(0) }
        return bytes
    }

    /// A map in format 12.
    static func groups(_ groups: [(start: Int, end: Int, glyph: Int)]) -> [UInt8] {
        uint16(12) + uint16(0) + uint32(16 + groups.count * 12) + uint32(0) + uint32(groups.count)
            + groups.flatMap { uint32($0.start) + uint32($0.end) + uint32($0.glyph) }
    }
}
