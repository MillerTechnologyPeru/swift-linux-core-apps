//
//  QRCode.swift
//  CoreApps
//

/// Text as a QR code that a phone's camera reads: ISO 18004, its bytes at
/// error correction level M, which survives a seventh of it being hidden.
public struct QRCode: Hashable, Sendable {

    /// How many modules there are on a side.
    public let size: Int

    /// Whether each module is dark, row by row.
    private var modules: [Bool]

    public func isDark(_ x: Int, _ y: Int) -> Bool {
        modules[y * size + x]
    }

    /// Error correction at level M for each version: its bytes in each
    /// block, and how many blocks.
    private static let correction = [
        (10, 1), (16, 1), (26, 1), (18, 2), (24, 2), (16, 4), (18, 4), (22, 4), (22, 5), (26, 5),
        (30, 5), (22, 8), (22, 9), (24, 9), (24, 10),
    ]

    /// `nil` for text too long for the sizes made here: 412 bytes.
    public init?(_ text: String) {
        let bytes = Array(text.utf8)
        guard let version = (1...Self.correction.count).first(where: { version in
            4 + (version < 10 ? 8 : 16) + bytes.count * 8 <= Self.dataBytes(version) * 8
        }) else { return nil }
        self.init(version: version, words: Self.words(bytes, version: version))
    }

    // MARK: What it says

    private static func rawBytes(_ version: Int) -> Int {
        var bits = (16 * version + 128) * version + 64
        if version >= 2 {
            let marks = version / 7 + 2
            bits -= (25 * marks - 10) * marks - 55
            if version >= 7 { bits -= 36 }
        }
        return bits / 8
    }

    private static func dataBytes(_ version: Int) -> Int {
        let (length, blocks) = correction[version - 1]
        return rawBytes(version) - length * blocks
    }

    /// The bytes with how many there are, padded, and with each block's
    /// error correction, in the order they're drawn.
    private static func words(_ bytes: [UInt8], version: Int) -> [UInt8] {
        var bits: [Bool] = []
        func add(_ value: Int, _ count: Int) {
            for bit in stride(from: count - 1, through: 0, by: -1) { bits.append(value >> bit & 1 == 1) }
        }
        let capacity = dataBytes(version)
        add(0b0100, 4)
        add(bytes.count, version < 10 ? 8 : 16)
        for byte in bytes { add(Int(byte), 8) }
        add(0, min(4, capacity * 8 - bits.count))
        add(0, (8 - bits.count % 8) % 8)
        var data = stride(from: 0, to: bits.count, by: 8).map { start in
            bits[start..<start + 8].reduce(UInt8(0)) { $0 << 1 | ($1 ? 1 : 0) }
        }
        var pad: UInt8 = 0xEC
        while data.count < capacity {
            data.append(pad)
            pad ^= 0xEC ^ 0x11
        }

        let (length, count) = correction[version - 1]
        // The last blocks have a byte more, when they don't come out even.
        let short = capacity / count, longer = capacity % count
        let divisor = Self.divisor(length)
        var blocks: [(data: [UInt8], correction: [UInt8])] = []
        var start = 0
        for index in 0..<count {
            let end = start + short + (index >= count - longer ? 1 : 0)
            let block = Array(data[start..<end])
            blocks.append((block, remainder(block, divisor)))
            start = end
        }
        var words: [UInt8] = []
        for index in 0...short {
            for block in blocks where index < block.data.count { words.append(block.data[index]) }
        }
        for index in 0..<length {
            for block in blocks { words.append(block.correction[index]) }
        }
        return words
    }

    /// Multiplies in the field the code's arithmetic is in.
    private static func multiply(_ a: UInt8, _ b: UInt8) -> UInt8 {
        var product = 0
        for bit in stride(from: 7, through: 0, by: -1) {
            product = product << 1 ^ (product >> 7) * 0x11D
            product ^= Int(b >> UInt8(bit) & 1) * Int(a)
        }
        return UInt8(truncatingIfNeeded: product)
    }

    private static func divisor(_ degree: Int) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: degree - 1) + [1]
        var root: UInt8 = 1
        for _ in 0..<degree {
            for index in 0..<degree {
                result[index] = multiply(result[index], root)
                if index + 1 < degree { result[index] ^= result[index + 1] }
            }
            root = multiply(root, 2)
        }
        return result
    }

    private static func remainder(_ data: [UInt8], _ divisor: [UInt8]) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: divisor.count)
        for byte in data {
            let factor = byte ^ result.removeFirst()
            result.append(0)
            for index in result.indices { result[index] ^= multiply(divisor[index], factor) }
        }
        return result
    }

    // MARK: Drawing it

    private init(version: Int, words: [UInt8]) {
        size = version * 4 + 17
        modules = [Bool](repeating: false, count: size * size)
        // What's drawn for the reader to find its way, and not as data.
        var isFixed = modules
        func fix(_ code: inout QRCode, _ x: Int, _ y: Int, _ isDark: Bool) {
            code.modules[y * code.size + x] = isDark
            isFixed[y * code.size + x] = true
        }
        for index in 0..<size {
            fix(&self, 6, index, index % 2 == 0)
            fix(&self, index, 6, index % 2 == 0)
        }
        for (x, y) in [(3, 3), (size - 4, 3), (3, size - 4)] {
            for dy in -4...4 {
                for dx in -4...4 where (0..<size).contains(x + dx) && (0..<size).contains(y + dy) {
                    let ring = max(abs(dx), abs(dy))
                    fix(&self, x + dx, y + dy, ring != 2 && ring != 4)
                }
            }
        }
        let marks = Self.alignment(version, size: size)
        for (row, y) in marks.enumerated() {
            for (column, x) in marks.enumerated() {
                let isCorner = (row == 0 && (column == 0 || column == marks.count - 1)) || (row == marks.count - 1 && column == 0)
                guard !isCorner else { continue }
                for dy in -2...2 {
                    for dx in -2...2 { fix(&self, x + dx, y + dy, max(abs(dx), abs(dy)) != 1) }
                }
            }
        }
        if version >= 7 {
            var rest = version
            for _ in 0..<12 { rest = rest << 1 ^ (rest >> 11) * 0x1F25 }
            let bits = version << 12 | rest
            for index in 0..<18 {
                let isDark = bits >> index & 1 == 1
                fix(&self, size - 11 + index % 3, index / 3, isDark)
                fix(&self, index / 3, size - 11 + index % 3, isDark)
            }
        }
        // Room for the format, until the mask it names is chosen.
        for (x, y) in Self.formatPlaces(size) { fix(&self, x, y, false) }
        fix(&self, 8, size - 8, true)

        // The data, up and down in columns of two from the right.
        var index = 0
        for right in stride(from: size - 1, through: 1, by: -2).map({ $0 <= 6 ? $0 - 1 : $0 }) {
            for step in 0..<size {
                for x in [right, right - 1] {
                    let isUpward = (right + 1) & 2 == 0
                    let y = isUpward ? size - 1 - step : step
                    if !isFixed[y * size + x], index < words.count * 8 {
                        modules[y * size + x] = words[index >> 3] >> UInt8(7 - index & 7) & 1 == 1
                        index += 1
                    }
                }
            }
        }

        // The mask that leaves the least for a reader to trip on.
        let plain = self
        var best: (penalty: Int, code: QRCode)?
        for mask in 0..<8 {
            var code = plain
            for y in 0..<size {
                for x in 0..<size where !isFixed[y * size + x] && Self.inverts(mask, x, y) {
                    code.modules[y * size + x].toggle()
                }
            }
            code.writeFormat(mask)
            let penalty = code.penalty
            if penalty < best?.penalty ?? .max { best = (penalty, code) }
        }
        modules = best!.code.modules
    }

    private static func alignment(_ version: Int, size: Int) -> [Int] {
        guard version > 1 else { return [] }
        let count = version / 7 + 2
        let step = (version * 8 + count * 3 + 5) / (count * 4 - 4) * 2
        return [6] + (0..<count - 1).map { size - 7 - $0 * step }.reversed()
    }

    private static func inverts(_ mask: Int, _ x: Int, _ y: Int) -> Bool {
        switch mask {
        case 0: (x + y) % 2 == 0
        case 1: y % 2 == 0
        case 2: x % 3 == 0
        case 3: (x + y) % 3 == 0
        case 4: (x / 3 + y / 2) % 2 == 0
        case 5: x * y % 2 + x * y % 3 == 0
        case 6: (x * y % 2 + x * y % 3) % 2 == 0
        default: ((x + y) % 2 + x * y % 3) % 2 == 0
        }
    }

    /// Where the format's 15 bits are, twice over.
    private static func formatPlaces(_ size: Int) -> [(Int, Int)] {
        let first = (0...5).map { (8, $0) } + [(8, 7), (8, 8), (7, 8)] + (9..<15).map { (14 - $0, 8) }
        let second = (0..<8).map { (size - 1 - $0, 8) } + (8..<15).map { (8, size - 15 + $0) }
        return first + second
    }

    private mutating func writeFormat(_ mask: Int) {
        // Level M is 0.
        var rest = mask
        for _ in 0..<10 { rest = rest << 1 ^ (rest >> 9) * 0x537 }
        let bits = (mask << 10 | rest) ^ 0x5412
        for (index, place) in Self.formatPlaces(size).enumerated() {
            modules[place.1 * size + place.0] = bits >> (index % 15) & 1 == 1
        }
    }

    private var penalty: Int {
        var total = 0
        let finder: [[Bool]] = [
            [true, false, true, true, true, false, true, false, false, false, false],
            [false, false, false, false, true, false, true, true, true, false, true],
        ]
        for line in 0..<size {
            for cells in [(0..<size).map { isDark($0, line) }, (0..<size).map { isDark(line, $0) }] {
                var run = 0
                for index in 0..<size {
                    run = index > 0 && cells[index] == cells[index - 1] ? run + 1 : 1
                    if run == 5 { total += 3 } else if run > 5 { total += 1 }
                    if index + 11 <= size, finder.contains(where: { $0.elementsEqual(cells[index..<index + 11]) }) { total += 40 }
                }
            }
        }
        for y in 0..<size - 1 {
            for x in 0..<size - 1 {
                let cell = isDark(x, y)
                if cell == isDark(x + 1, y), cell == isDark(x, y + 1), cell == isDark(x + 1, y + 1) { total += 3 }
            }
        }
        let dark = modules.count(where: \.self)
        return total + abs(dark * 20 - modules.count * 10) / modules.count * 10
    }
}

public extension WiFiNetwork {

    /// What a phone's camera joins a network with, as a QR code's text.
    static func shareText(name: String, password: String?, isHidden: Bool = false) -> String {
        func escaped(_ text: String) -> String {
            String(text.flatMap { "\\;,:\"".contains($0) ? ["\\", $0] : [$0] })
        }
        return "WIFI:T:" + (password == nil ? "nopass" : "WPA") + ";S:" + escaped(name) + ";"
            + (password.map { "P:" + escaped($0) + ";" } ?? "") + (isHidden ? "H:true;" : "") + ";"
    }
}
