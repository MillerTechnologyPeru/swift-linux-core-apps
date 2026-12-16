//
//  OpenTypeFile.swift
//  CoreApps
//

import Foundation

/// A TrueType or OpenType font file, read for what neither fontconfig nor
/// Core Text tells on both platforms: who made the font and under what
/// license, the axes it varies along, and the characters it has.
///
/// It reads tables only as they're asked for, and takes nothing the file
/// says on trust: a damaged file gives less, never a crash. Other kinds of
/// font, such as Type 1 and WOFF, aren't read.
public struct OpenTypeFile: Sendable {

    /// The faces, in the file's order: one, or each of a collection's.
    public let faces: [OpenTypeFace]

    /// Reads a file, or gives `nil` where it isn't a TrueType or OpenType
    /// font.
    public init?(data: Data) {
        let reader = OpenTypeReader(data)
        guard let tag = reader.tag(at: 0) else { return nil }
        if tag == "ttcf" {
            guard let count = reader.uint32(at: 8) else { return nil }
            // As many as the file has room to list.
            let offsets = (0 ..< min(Int(count), reader.count / 4))
                .compactMap { reader.uint32(at: 12 + $0 * 4) }
            faces = offsets.compactMap { OpenTypeFace(reader, at: Int($0)) }
        } else {
            faces = [OpenTypeFace(reader, at: 0)].compactMap { $0 }
        }
        if faces.isEmpty { return nil }
    }

    public init?(contentsOf file: URL) {
        // Mapped, since fonts for Chinese and Japanese are large and only
        // some tables are read. Elsewhere than on Apple's platforms, what's
        // mapped if it's safe never is.
        #if canImport(Darwin)
        let options = Data.ReadingOptions.mappedIfSafe
        #else
        let options = Data.ReadingOptions.alwaysMapped
        #endif
        guard let data = try? Data(contentsOf: file, options: options) else { return nil }
        self.init(data: data)
    }

    /// The face a `FontFace` is of, by PostScript name where the file has
    /// several. An instance of a variable font is of its font's one face.
    public func face(for face: FontFace) -> OpenTypeFace? {
        if faces.count == 1 { return faces[0] }
        if let name = face.postScriptName, let match = faces.first(where: { $0.name(.postScriptName) == name }) {
            return match
        }
        // fontconfig keeps an instance's number in the upper bits.
        let index = face.id.index & 0xFFFF
        return faces.indices.contains(index) ? faces[index] : nil
    }
}

/// One face of an OpenType file.
public struct OpenTypeFace: Sendable {

    private let reader: OpenTypeReader

    private let tables: [String: Range<Int>]

    fileprivate init?(_ reader: OpenTypeReader, at offset: Int) {
        guard let version = reader.uint32(at: offset),
              // 1.0, "OTTO", "true".
              [0x0001_0000, 0x4F54_544F, 0x7472_7565].contains(version),
              let count = reader.uint16(at: offset + 4) else { return nil }
        var tables: [String: Range<Int>] = [:]
        for index in 0 ..< Int(count) {
            let record = offset + 12 + index * 16
            guard let tag = reader.tag(at: record),
                  let start = reader.uint32(at: record + 8),
                  let length = reader.uint32(at: record + 12) else { break }
            let range = Int(start) ..< Int(start) + Int(length)
            guard range.upperBound <= reader.count else { continue }
            tables[tag] = range
        }
        guard !tables.isEmpty else { return nil }
        self.reader = reader
        self.tables = tables
    }

    private func table(_ tag: String) -> OpenTypeReader? {
        tables[tag].map(reader.slice)
    }
}

// MARK: - Names

extension OpenTypeFace {

    /// What a string in a font's `name` table is.
    public struct NameID: RawRepresentable, Hashable, Sendable {

        public var rawValue: UInt16

        public init(rawValue: UInt16) {
            self.rawValue = rawValue
        }

        public static let copyright = NameID(rawValue: 0)
        public static let family = NameID(rawValue: 1)
        public static let style = NameID(rawValue: 2)
        public static let fullName = NameID(rawValue: 4)
        public static let version = NameID(rawValue: 5)
        public static let postScriptName = NameID(rawValue: 6)
        public static let trademark = NameID(rawValue: 7)
        public static let manufacturer = NameID(rawValue: 8)
        public static let designer = NameID(rawValue: 9)
        public static let description = NameID(rawValue: 10)
        public static let manufacturerURL = NameID(rawValue: 11)
        public static let designerURL = NameID(rawValue: 12)
        public static let license = NameID(rawValue: 13)
        public static let licenseURL = NameID(rawValue: 14)
        public static let sampleText = NameID(rawValue: 19)
    }

    /// A string the font gives, in English where it has it and otherwise in
    /// the first language it has it in.
    public func name(_ id: NameID) -> String? {
        guard let table = table("name"),
              let count = table.uint16(at: 2),
              let strings = table.uint16(at: 4) else { return nil }
        var best: (rank: Int, text: String)?
        for index in 0 ..< Int(count) {
            let record = 6 + index * 12
            guard let platform = table.uint16(at: record),
                  let encoding = table.uint16(at: record + 2),
                  let language = table.uint16(at: record + 4),
                  let recordID = table.uint16(at: record + 6),
                  let length = table.uint16(at: record + 8),
                  let offset = table.uint16(at: record + 10) else { break }
            guard recordID == id.rawValue else { continue }
            let rank: Int
            let isUTF16: Bool
            switch (platform, encoding) {
            case (3, 0), (3, 1), (3, 10):
                // English of the United States, then any other English.
                rank = language == 0x0409 ? 0 : language & 0x3FF == 0x09 ? 1 : 4
                isUTF16 = true
            case (0, _):
                rank = 2
                isUTF16 = true
            case (1, 0):
                rank = language == 0 ? 3 : 5
                isUTF16 = false
            default:
                continue
            }
            if let best, best.rank <= rank { continue }
            guard let bytes = table.bytes(at: Int(strings) + Int(offset), count: Int(length)),
                  let text = String(data: bytes, encoding: isUTF16 ? .utf16BigEndian : .macOSRoman)?
                    .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
                  !text.isEmpty else { continue }
            best = (rank, text)
        }
        return best?.text
    }
}

// MARK: - Licensing and looks

extension OpenTypeFace {

    /// What the font's maker lets be done with it inside a document.
    public enum Embedding: Hashable, Sendable {
        /// Embedded and installed by who gets the document.
        case installable
        /// Embedded in documents that can be edited.
        case editable
        /// Embedded for reading and printing only.
        case previewAndPrint
        /// Not embedded without the maker's permission.
        case restricted
    }

    /// Whether the font may be embedded, as its `OS/2` table says.
    public var embedding: Embedding? {
        guard let type = table("OS/2")?.uint16(at: 8) else { return nil }
        // Where several are given, the least restrictive one counts.
        if type & 0x8 != 0 { return .editable }
        if type & 0x4 != 0 { return .previewAndPrint }
        if type & 0x2 != 0 { return .restricted }
        return .installable
    }

    /// The four-letter code of the font's vendor, such as "GOOG".
    public var vendor: String? {
        guard let tag = table("OS/2")?.tag(at: 58) else { return nil }
        let code = tag.trimmingCharacters(in: .whitespaces.union(.controlCharacters))
        return code.isEmpty ? nil : code
    }

    /// The weight class: 400 is regular, 700 bold.
    public var weightClass: Int? {
        table("OS/2")?.uint16(at: 4).map(Int.init)
    }

    /// What the font looks like, as its `OS/2` table says.
    var category: FontCategory? {
        guard let table = table("OS/2"), let familyClass = table.uint16(at: 30) else { return nil }
        return FontCategory(familyClass: familyClass, panose: table.bytes(at: 32, count: 10).map(Array.init) ?? [])
    }

    /// Whether the font is said to be of fixed width, by its `post` table or
    /// by PANOSE. Some of its characters may still be wider, which font
    /// systems that measure them hold against it.
    var isFixedWidth: Bool {
        if let isFixedPitch = table("post")?.uint32(at: 12), isFixedPitch != 0 { return true }
        guard let panose = table("OS/2")?.bytes(at: 32, count: 10).map(Array.init) else { return false }
        // The fourth digit is the proportion of text fonts only. Some leave
        // the first at 0, which is any.
        return (panose[0] == 0 || panose[0] == 2) && panose[3] == 9
    }
}

// MARK: - Variations

extension OpenTypeFace {

    /// A way a variable font can vary, such as its weight.
    public struct Axis: Hashable, Sendable {

        /// The axis's four-letter tag, such as "wght".
        public var tag: String

        public var name: String

        public var range: ClosedRange<Double>

        public var defaultValue: Double

        /// Whether the maker asks for the axis not to be shown.
        public var isHidden: Bool
    }

    /// A point on the axes the font has a name for, such as "Light".
    public struct NamedInstance: Hashable, Sendable {

        public var name: String

        /// The value on each axis, in their order.
        public var coordinates: [Double]
    }

    /// The axes of a variable font. Other fonts have none.
    public var axes: [Axis] {
        guard let table = table("fvar"), let layout = VariationLayout(table) else { return [] }
        return (0 ..< layout.axisCount).compactMap { index in
            let record = layout.axes + index * layout.axisSize
            guard let tag = table.tag(at: record),
                  let lower = table.fixed(at: record + 4),
                  let value = table.fixed(at: record + 8),
                  let upper = table.fixed(at: record + 12),
                  let flags = table.uint16(at: record + 16),
                  let nameID = table.uint16(at: record + 18),
                  lower <= upper else { return nil }
            return Axis(
                tag: tag,
                name: name(NameID(rawValue: nameID)) ?? tag,
                range: lower ... upper,
                defaultValue: value,
                isHidden: flags & 1 != 0
            )
        }
    }

    /// The instances a variable font names.
    public var namedInstances: [NamedInstance] {
        guard let table = table("fvar"), let layout = VariationLayout(table) else { return [] }
        return (0 ..< layout.instanceCount).compactMap { index in
            let record = layout.instances + index * layout.instanceSize
            guard let nameID = table.uint16(at: record),
                  let name = name(NameID(rawValue: nameID)) else { return nil }
            let coordinates = (0 ..< layout.axisCount).compactMap { table.fixed(at: record + 4 + $0 * 4) }
            guard coordinates.count == layout.axisCount else { return nil }
            return NamedInstance(name: name, coordinates: coordinates)
        }
    }

    /// Where the records of an `fvar` table are.
    private struct VariationLayout {

        var axes: Int
        var axisCount: Int
        var axisSize: Int
        var instanceCount: Int
        var instanceSize: Int

        var instances: Int { axes + axisCount * axisSize }

        init?(_ table: OpenTypeReader) {
            guard let axes = table.uint16(at: 4),
                  let axisCount = table.uint16(at: 8),
                  let axisSize = table.uint16(at: 10),
                  let instanceCount = table.uint16(at: 12),
                  let instanceSize = table.uint16(at: 14),
                  axisSize >= 20, Int(instanceSize) >= 4 + Int(axisCount) * 4,
                  Int(axes) + Int(axisCount) * Int(axisSize) <= table.count else { return nil }
            self.axes = Int(axes)
            self.axisCount = Int(axisCount)
            self.axisSize = Int(axisSize)
            self.instanceCount = Int(instanceCount)
            self.instanceSize = Int(instanceSize)
        }
    }
}

// MARK: - Characters

extension OpenTypeFace {

    /// The characters the font has glyphs for, as ranges of Unicode scalars,
    /// in order and apart from each other.
    public var characterRanges: [ClosedRange<UInt32>] {
        guard let table = table("cmap"), let count = table.uint16(at: 2) else { return [] }
        var best: (rank: Int, offset: Int)?
        for index in 0 ..< Int(count) {
            let record = 4 + index * 8
            guard let platform = table.uint16(at: record),
                  let encoding = table.uint16(at: record + 2),
                  let offset = table.uint32(at: record + 4) else { break }
            // The ones with all of Unicode first, then those with only its
            // first 65,536 characters.
            let rank: Int
            switch (platform, encoding) {
            case (3, 10): rank = 0
            case (0, 4), (0, 6): rank = 1
            case (3, 1): rank = 2
            case (0, 0 ... 3): rank = 3
            // A symbol font's, in the private use area.
            case (3, 0): rank = 4
            default: continue
            }
            if best.map({ rank < $0.rank }) ?? true {
                best = (rank, Int(offset))
            }
        }
        guard let offset = best?.offset, offset < table.count else { return [] }
        let map = table.slice(offset ..< table.count)
        var ranges = CharacterRanges()
        switch map.uint16(at: 0) {
        case 4: Self.readSegments(map, into: &ranges)
        case 6: Self.readTrimmedArray(map, into: &ranges)
        case 12: Self.readGroups(map, into: &ranges)
        default: break
        }
        return ranges.ranges
    }

    /// Format 4: segments of the first 65,536 characters.
    private static func readSegments(_ map: OpenTypeReader, into ranges: inout CharacterRanges) {
        guard let doubled = map.uint16(at: 6) else { return }
        let size = Int(doubled) & ~1
        let ends = 14, starts = ends + size + 2, deltas = starts + size, offsets = deltas + size
        for position in stride(from: 0, to: size, by: 2) {
            guard let end = map.uint16(at: ends + position),
                  let start = map.uint16(at: starts + position),
                  let delta = map.uint16(at: deltas + position),
                  let offset = map.uint16(at: offsets + position) else { return }
            // The segments are in order; one that isn't is damage.
            guard start <= end, UInt32(start) >= ranges.next else { continue }
            for code in start ... end where code != 0xFFFF {
                let glyph: UInt16
                if offset == 0 {
                    glyph = code &+ delta
                } else {
                    // Counted from where the offset itself is.
                    let place = offsets + position + Int(offset) + Int(code - start) * 2
                    guard let listed = map.uint16(at: place) else { break }
                    glyph = listed == 0 ? 0 : listed &+ delta
                }
                if glyph != 0 { ranges.append(UInt32(code)) }
            }
        }
    }

    /// Format 6: one run of characters.
    private static func readTrimmedArray(_ map: OpenTypeReader, into ranges: inout CharacterRanges) {
        guard let first = map.uint16(at: 6), let count = map.uint16(at: 8) else { return }
        for index in 0 ..< Int(count) {
            guard let glyph = map.uint16(at: 10 + index * 2) else { return }
            if glyph != 0 { ranges.append(UInt32(first) + UInt32(index)) }
        }
    }

    /// Format 12: groups of characters, from all of Unicode.
    private static func readGroups(_ map: OpenTypeReader, into ranges: inout CharacterRanges) {
        guard let count = map.uint32(at: 12) else { return }
        for index in 0 ..< Int(count) {
            let record = 16 + index * 12
            guard var start = map.uint32(at: record),
                  let end = map.uint32(at: record + 4),
                  let glyph = map.uint32(at: record + 8) else { return }
            // The first character of a group from glyph 0 has none.
            if glyph == 0 { start &+= 1 }
            guard start <= end, end <= 0x10FFFF, start >= ranges.next else { continue }
            ranges.append(start ... end)
        }
    }

    /// Ranges being put together from characters in order.
    private struct CharacterRanges {

        private(set) var ranges: [ClosedRange<UInt32>] = []

        /// The first character after those there are.
        var next: UInt32 { ranges.last.map { $0.upperBound + 1 } ?? 0 }

        mutating func append(_ code: UInt32) {
            append(code ... code)
        }

        mutating func append(_ range: ClosedRange<UInt32>) {
            if let last = ranges.last, last.upperBound + 1 == range.lowerBound {
                ranges[ranges.count - 1] = last.lowerBound ... range.upperBound
            } else {
                ranges.append(range)
            }
        }
    }
}

// MARK: - Reading

/// Reads the big-endian numbers of an OpenType file, or of one table of it,
/// giving `nil` past the end.
struct OpenTypeReader: Sendable {

    private let data: Data

    init(_ data: Data) {
        self.data = data
    }

    var count: Int { data.count }

    /// Part of what this reads, which must be inside it.
    func slice(_ range: Range<Int>) -> OpenTypeReader {
        OpenTypeReader(data[data.startIndex + range.lowerBound ..< data.startIndex + range.upperBound])
    }

    func bytes(at offset: Int, count: Int) -> Data? {
        guard offset >= 0, count >= 0, offset <= data.count - count else { return nil }
        return data[data.startIndex + offset ..< data.startIndex + offset + count]
    }

    func uint16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset <= data.count - 2 else { return nil }
        let start = data.startIndex + offset
        return UInt16(data[start]) << 8 | UInt16(data[start + 1])
    }

    func uint32(at offset: Int) -> UInt32? {
        guard let high = uint16(at: offset), let low = uint16(at: offset + 2) else { return nil }
        return UInt32(high) << 16 | UInt32(low)
    }

    /// A signed number with 16 bits after the point.
    func fixed(at offset: Int) -> Double? {
        uint32(at: offset).map { Double(Int32(bitPattern: $0)) / 65536 }
    }

    /// Four letters that name something.
    func tag(at offset: Int) -> String? {
        bytes(at: offset, count: 4).map { String(decoding: $0, as: UTF8.self) }
    }
}
