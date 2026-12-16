//
//  JPEGImage.swift
//  CoreApps
//

import Foundation

/// A JPEG picture's pixels: what cameras and the web make, which Cacao
/// doesn't read itself. Sequential and progressive pictures in gray or
/// color are read; the rare arithmetic-coded, lossless and CMYK ones aren't.
/// The picture is turned as its camera was held.
public struct JPEGImage: Sendable {

    public let width: Int

    public let height: Int

    /// RGBA, 8 bits each, every pixel opaque, rows from the top.
    public let pixels: Data

    /// - Parameter isReduced: Reads it an eighth as wide and high, which is
    ///   quick, for a picture shown small.
    public init?(_ data: Data, isReduced: Bool = false) {
        let image: (width: Int, height: Int, pixels: [UInt8])? = data.withUnsafeBytes { bytes in
            var decoder = JPEGDecoder(bytes.bindMemory(to: UInt8.self))
            return decoder.decode(isReduced: isReduced)
        }
        guard let image else { return nil }
        width = image.width
        height = image.height
        pixels = Data(image.pixels)
    }

    private init(width: Int, height: Int, pixels: Data) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// The picture a whole number of times smaller, so that neither side is
    /// longer than one: a camera's has more pixels than any screen, and than
    /// some graphics cards take.
    public func fitting(_ longest: Int) -> JPEGImage {
        let times = (max(width, height) + longest - 1) / longest
        guard longest > 0, times > 1, min(width, height) >= times else { return self }
        let width = width / times, height = height / times
        var small = [UInt8](repeating: 255, count: width * height * 4)
        pixels.withUnsafeBytes { pixels in
            for y in 0..<height {
                for x in 0..<width {
                    for channel in 0..<3 {
                        var sum = 0
                        for row in 0..<times {
                            let start = ((y * times + row) * self.width + x * times) * 4 + channel
                            for column in 0..<times {
                                sum += Int(pixels[start + column * 4])
                            }
                        }
                        small[(y * width + x) * 4 + channel] = UInt8(sum / (times * times))
                    }
                }
            }
        }
        return JPEGImage(width: width, height: height, pixels: Data(small))
    }

    /// Whether data starts as a JPEG's does.
    public static func isJPEG(_ data: Data) -> Bool {
        data.starts(with: [0xFF, 0xD8, 0xFF])
    }
}

/// Reads one picture. Everything in the file is checked before it's used as
/// a place or a count: a damaged file gives no picture, or a damaged one.
private struct JPEGDecoder {

    /// A plane of the picture: its brightness, or a part of its color.
    struct Component {
        var id: UInt8
        /// How many blocks of it there are across and down in each unit.
        var h: Int
        var v: Int
        var table: Int
        var blocksAcross = 0
        var blocksDown = 0
        var coefficients: [Int16] = []
        var lastDC = 0
    }

    private let bytes: UnsafeBufferPointer<UInt8>
    private var position = 0

    private var width = 0
    private var height = 0
    private var isProgressive = false
    /// How many of a block's coefficients are kept: all of them, or the
    /// first, its average, which is all a reduced picture is made from.
    private var kept = 64
    private var components: [Component] = []
    private var quantization = [[UInt16]?](repeating: nil, count: 4)
    /// For each code of 16 bits that starts with a symbol's: its length and
    /// the symbol, or 0 for none.
    private var dcTables = [[UInt16]?](repeating: nil, count: 4)
    private var acTables = [[UInt16]?](repeating: nil, count: 4)
    private var restartInterval = 0
    private var orientation = 1
    private var isRGB = false

    // Bits not used yet, the next at the top.
    private var bits: UInt64 = 0
    private var bitCount = 0

    /// Blocks still to come with nothing in them.
    private var emptyRun = 0

    init(_ bytes: UnsafeBufferPointer<UInt8>) {
        self.bytes = bytes
    }

    // MARK: Segments

    mutating func decode(isReduced: Bool) -> (width: Int, height: Int, pixels: [UInt8])? {
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        position = 2
        kept = isReduced ? 1 : 64
        var hasScan = false
        while let marker = nextMarker() {
            if marker == 0xD9 { break }
            if (0xD0...0xD8).contains(marker) || marker == 0x01 { continue }
            guard let length = word(), length >= 2, position + length - 2 <= bytes.count else { break }
            let end = position + length - 2
            switch marker {
            case 0xC0, 0xC1, 0xC2:
                isProgressive = marker == 0xC2
                guard components.isEmpty, readFrame(to: end) else { return nil }
            case 0xC3, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF:
                return nil
            case 0xC4:
                guard readCodes(to: end) else { return nil }
            case 0xDB:
                guard readQuantization(to: end) else { return nil }
            case 0xDD:
                restartInterval = word() ?? 0
            case 0xE1:
                readOrientation(to: end)
            case 0xEE:
                // Adobe's says when the color isn't YCbCr.
                if end - position >= 12, bytes[position] == UInt8(ascii: "A"), bytes[position + 1] == UInt8(ascii: "d") {
                    isRGB = bytes[position + 11] == 0
                }
            case 0xDA:
                guard !components.isEmpty else { return nil }
                // What was read before a fault is shown.
                guard readScan(to: end) else {
                    return hasScan ? picture(isReduced: isReduced) : nil
                }
                hasScan = true
                continue
            default:
                break
            }
            position = end
        }
        return hasScan ? picture(isReduced: isReduced) : nil
    }

    private mutating func nextMarker() -> UInt8? {
        while position + 1 < bytes.count {
            if bytes[position] == 0xFF, bytes[position + 1] != 0, bytes[position + 1] != 0xFF {
                position += 2
                return bytes[position - 1]
            }
            position += 1
        }
        return nil
    }

    private mutating func byte() -> Int? {
        guard position < bytes.count else { return nil }
        position += 1
        return Int(bytes[position - 1])
    }

    private mutating func word() -> Int? {
        guard let high = byte(), let low = byte() else { return nil }
        return high << 8 | low
    }

    private mutating func readFrame(to end: Int) -> Bool {
        guard byte() == 8, let height = word(), let width = word(), let count = byte(),
              width > 0, height > 0, width * height <= 100_000_000, count == 1 || count == 3, position + count * 3 <= end
        else { return false }
        self.width = width
        self.height = height
        for _ in 0..<count {
            guard let id = byte(), let sampling = byte(), let table = byte(), table < 4 else { return false }
            let h = sampling >> 4, v = sampling & 15
            guard (1...4).contains(h), (1...4).contains(v) else { return false }
            components.append(Component(id: UInt8(id), h: h, v: v, table: table))
        }
        if count == 1 {
            // Alone, a plane has one block in a unit whatever it says.
            components[0].h = 1
            components[0].v = 1
        }
        for index in components.indices {
            components[index].blocksAcross = unitsAcross * components[index].h
            components[index].blocksDown = unitsDown * components[index].v
            components[index].coefficients = [Int16](repeating: 0, count: components[index].blocksAcross * components[index].blocksDown * kept)
        }
        if count == 3, components.map(\.id) == [82, 71, 66] {
            isRGB = true
        }
        return true
    }

    private var mostAcross: Int { components.map(\.h).max() ?? 1 }
    private var mostDown: Int { components.map(\.v).max() ?? 1 }
    private var unitsAcross: Int { (width + mostAcross * 8 - 1) / (mostAcross * 8) }
    private var unitsDown: Int { (height + mostDown * 8 - 1) / (mostDown * 8) }

    private mutating func readQuantization(to end: Int) -> Bool {
        while position < end {
            guard let info = byte(), info & 15 < 4 else { return false }
            var table = [UInt16](repeating: 1, count: 64)
            for index in 0..<64 {
                guard let value = info >> 4 == 0 ? byte() : word() else { return false }
                table[Self.zigzag[index]] = UInt16(value)
            }
            quantization[info & 15] = table
        }
        return true
    }

    private mutating func readCodes(to end: Int) -> Bool {
        while position < end {
            guard let info = byte(), info & 15 < 4, info >> 4 < 2, position + 16 <= end else { return false }
            let counts = (0..<16).map { Int(bytes[position + $0]) }
            position += 16
            guard position + counts.reduce(0, +) <= end else { return false }
            var table = [UInt16](repeating: 0, count: 65536)
            var code = 0
            for (index, count) in counts.enumerated() {
                let length = index + 1
                for _ in 0..<count {
                    let symbol = UInt16(bytes[position])
                    position += 1
                    let first = code << (16 - length)
                    let next = first + (1 << (16 - length))
                    guard next <= 65536 else { return false }
                    for entry in first..<next {
                        table[entry] = UInt16(length) << 8 | symbol
                    }
                    code += 1
                }
                code <<= 1
            }
            if info >> 4 == 0 {
                dcTables[info & 15] = table
            } else {
                acTables[info & 15] = table
            }
        }
        return true
    }

    /// How the camera was held, from the first directory of its Exif.
    private mutating func readOrientation(to end: Int) {
        let start = position + 6
        guard end - position > 14, bytes[position..<(position + 4)].elementsEqual("Exif".utf8) else { return }
        let isLittle = bytes[start] == UInt8(ascii: "I")
        func number(_ offset: Int, _ count: Int) -> Int? {
            guard offset >= 0, start + offset + count <= end else { return nil }
            let value = bytes[(start + offset)..<(start + offset + count)]
            return isLittle ? value.reversed().reduce(0) { $0 << 8 | Int($1) } : value.reduce(0) { $0 << 8 | Int($1) }
        }
        guard let directory = number(4, 4), let count = number(directory, 2) else { return }
        for index in 0..<min(count, 200) {
            let entry = directory + 2 + index * 12
            if number(entry, 2) == 0x0112, let value = number(entry + 8, 2), (1...8).contains(value) {
                orientation = value
                return
            }
        }
    }

    // MARK: Bits

    private mutating func fill() {
        while bitCount <= 48 {
            var next: UInt8 = 0
            if position < bytes.count {
                next = bytes[position]
                if next == 0xFF {
                    if position + 1 < bytes.count, bytes[position + 1] == 0 {
                        position += 2
                    } else {
                        // A marker: there's nothing but zeros until it.
                        next = 0
                    }
                } else {
                    position += 1
                }
            }
            bits |= UInt64(next) << UInt64(56 - bitCount)
            bitCount += 8
        }
    }

    private mutating func take(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        if bitCount < count { fill() }
        let value = Int(bits >> UInt64(64 - count))
        bits <<= UInt64(count)
        bitCount -= count
        return value
    }

    /// A number of `count` bits, whose first says its sign.
    private mutating func number(_ count: Int) -> Int {
        guard count > 0 else { return 0 }
        let value = take(count)
        return value < 1 << (count - 1) ? value - (1 << count) + 1 : value
    }

    private mutating func symbol(_ table: UnsafeBufferPointer<UInt16>) -> Int? {
        if bitCount < 16 { fill() }
        let entry = table[Int(bits >> 48)]
        let length = Int(entry >> 8)
        guard length > 0 else { return nil }
        bits <<= UInt64(length)
        bitCount -= length
        return Int(entry & 0xFF)
    }

    // MARK: Scans

    private struct Scan {
        var first: Int
        var last: Int
        /// The bit being added to what came before, and how far up it is.
        var isRefining: Bool
        var shift: Int
    }

    private mutating func readScan(to end: Int) -> Bool {
        guard let count = byte(), (1...components.count).contains(count), position + count * 2 + 3 <= end else { return false }
        var parts: [(component: Int, dc: Int, ac: Int)] = []
        for _ in 0..<count {
            guard let id = byte(), let tables = byte(),
                  let component = components.firstIndex(where: { Int($0.id) == id }),
                  !parts.contains(where: { $0.component == component }), tables >> 4 < 4, tables & 15 < 4
            else { return false }
            parts.append((component, tables >> 4, tables & 15))
        }
        guard let first = byte(), var last = byte(), let approximation = byte() else { return false }
        if !isProgressive { last = 63 }
        guard first <= last, last < 64, first == 0 || count == 1, approximation & 15 < 14,
              !isProgressive || first > 0 || last == 0
        else { return false }
        let scan = Scan(first: first, last: last, isRefining: isProgressive && approximation >> 4 != 0, shift: isProgressive ? approximation & 15 : 0)
        position = end
        // Nothing in this one is kept.
        if first >= kept { return true }
        bits = 0
        bitCount = 0
        emptyRun = 0
        for part in parts {
            components[part.component].lastDC = 0
            guard first > 0 || scan.isRefining || dcTables[part.dc] != nil, last == 0 || acTables[part.ac] != nil else { return false }
        }

        // A plane alone in a scan has only the blocks that show.
        let across: Int, down: Int
        if count == 1 {
            let component = components[parts[0].component]
            across = ((width * component.h + mostAcross - 1) / mostAcross + 7) / 8
            down = ((height * component.v + mostDown - 1) / mostDown + 7) / 8
        } else {
            across = unitsAcross
            down = unitsDown
        }
        let none = [UInt16](repeating: 0, count: 65536)
        let tables = parts.map { (dc: dcTables[$0.dc] ?? none, ac: acTables[$0.ac] ?? none) }
        var untilRestart = restartInterval
        for unit in 0..<(across * down) {
            if restartInterval > 0 {
                if untilRestart == 0 {
                    guard restart() else { return true }
                    untilRestart = restartInterval
                }
                untilRestart -= 1
            }
            let x = unit % across, y = unit / across
            for (index, part) in parts.enumerated() {
                let h = count == 1 ? 1 : components[part.component].h
                let v = count == 1 ? 1 : components[part.component].v
                for row in 0..<v {
                    for column in 0..<h {
                        let block = ((y * v + row) * components[part.component].blocksAcross + x * h + column) * kept
                        guard readBlock(block, of: part.component, scan, tables[index].dc, tables[index].ac) else { return false }
                    }
                }
            }
        }
        return true
    }

    /// Goes to the next restart marker. False when the scan ends before it.
    private mutating func restart() -> Bool {
        bits = 0
        bitCount = 0
        emptyRun = 0
        for index in components.indices {
            components[index].lastDC = 0
        }
        guard let marker = nextMarker() else { return false }
        guard (0xD0...0xD7).contains(marker) else {
            position -= 2
            return false
        }
        return true
    }

    private mutating func readBlock(_ start: Int, of index: Int, _ scan: Scan, _ dc: [UInt16], _ ac: [UInt16]) -> Bool {
        dc.withUnsafeBufferPointer { dc in
            ac.withUnsafeBufferPointer { ac in
                readBlock(start, of: index, scan, dc, ac)
            }
        }
    }

    private mutating func readBlock(
        _ start: Int, of index: Int, _ scan: Scan,
        _ dc: UnsafeBufferPointer<UInt16>, _ ac: UnsafeBufferPointer<UInt16>
    ) -> Bool {
        var place = scan.first
        if place == 0 {
            if scan.isRefining {
                if take(1) == 1 {
                    components[index].coefficients[start] |= Int16(1 << scan.shift)
                }
            } else {
                guard let size = symbol(dc), size <= 16 else { return false }
                // As far as a file can take it, it wraps rather than traps.
                components[index].lastDC = Int(Int32(truncatingIfNeeded: components[index].lastDC + number(size)))
                components[index].coefficients[start] = Int16(truncatingIfNeeded: components[index].lastDC << scan.shift)
            }
            place = 1
        }
        guard scan.last > 0 else { return true }
        return scan.isRefining ? refine(start, of: index, from: place, scan, ac) : readRest(start, of: index, from: place, scan, ac)
    }

    private mutating func readRest(
        _ start: Int, of index: Int, from first: Int, _ scan: Scan, _ ac: UnsafeBufferPointer<UInt16>
    ) -> Bool {
        if emptyRun > 0 {
            emptyRun -= 1
            return true
        }
        var place = first
        while place <= scan.last {
            guard let code = symbol(ac) else { return false }
            let zeros = code >> 4, size = code & 15
            if size == 0 {
                if zeros == 15 {
                    place += 16
                    continue
                }
                // The rest of this block is empty, and of some after it.
                emptyRun = (1 << zeros) + take(zeros) - 1
                return isProgressive || zeros == 0
            }
            place += zeros
            guard place <= scan.last else { return false }
            let value = Int16(truncatingIfNeeded: number(size) << scan.shift)
            if kept > 1 {
                components[index].coefficients[start + Self.zigzag[place]] = value
            }
            place += 1
        }
        return true
    }

    /// Adds a bit to the coefficients there are, among which new ones come.
    private mutating func refine(
        _ start: Int, of index: Int, from first: Int, _ scan: Scan, _ ac: UnsafeBufferPointer<UInt16>
    ) -> Bool {
        let one = Int16(1 << scan.shift)
        var place = first

        /// Refines what's at a place if there's something. True if so.
        func refined(_ place: Int, _ decoder: inout JPEGDecoder) -> Bool {
            let at = start + Self.zigzag[place]
            let value = decoder.components[index].coefficients[at]
            guard value != 0 else { return false }
            if decoder.take(1) == 1, value & one == 0 {
                decoder.components[index].coefficients[at] = value > 0 ? value &+ one : value &- one
            }
            return true
        }

        if emptyRun == 0 {
            while place <= scan.last {
                guard let code = symbol(ac) else { return false }
                var zeros = code >> 4
                let size = code & 15
                var new: Int16 = 0
                if size == 0 {
                    if zeros < 15 {
                        emptyRun = (1 << zeros) + take(zeros)
                        break
                    }
                } else {
                    guard size == 1 else { return false }
                    new = take(1) == 1 ? one : -one
                }
                while place <= scan.last {
                    if !refined(place, &self) {
                        if zeros == 0 {
                            if new != 0 {
                                components[index].coefficients[start + Self.zigzag[place]] = new
                            }
                            place += 1
                            break
                        }
                        zeros -= 1
                    }
                    place += 1
                }
            }
        }
        if emptyRun > 0 {
            while place <= scan.last {
                _ = refined(place, &self)
                place += 1
            }
            emptyRun -= 1
        }
        return true
    }

    // MARK: The picture

    /// A plane's samples: a block's 8 by 8, or its average alone.
    private func samples(of component: Component, isReduced: Bool) -> (across: Int, down: Int, samples: [UInt8]) {
        let table = quantization[component.table] ?? [UInt16](repeating: 1, count: 64)
        if isReduced {
            let samples = (0..<(component.blocksAcross * component.blocksDown)).map { block in
                UInt8(clamping: (Int(component.coefficients[block]) * Int(table[0]) + 1024) >> 3)
            }
            return (component.blocksAcross, component.blocksDown, samples)
        }
        let across = component.blocksAcross * 8, down = component.blocksDown * 8
        let scales: [Float] = [1, 1.387039845, 1.306562965, 1.175875602, 1, 0.785694958, 0.541196100, 0.275899379]
        let factors = (0..<64).map { Float(table[$0]) * scales[$0 / 8] * scales[$0 % 8] / 8 }
        var samples = [UInt8](repeating: 0, count: across * down)
        var block = [Float](repeating: 0, count: 64)
        component.coefficients.withUnsafeBufferPointer { coefficients in
            factors.withUnsafeBufferPointer { factors in
                samples.withUnsafeMutableBufferPointer { samples in
                    block.withUnsafeMutableBufferPointer { block in
                        for row in 0..<component.blocksDown {
                            for column in 0..<component.blocksAcross {
                                let start = (row * component.blocksAcross + column) * 64
                                for index in 0..<64 {
                                    block[index] = Float(coefficients[start + index]) * factors[index]
                                }
                                for index in 0..<8 { Self.transform(block, from: index, by: 8) }
                                for index in 0..<8 { Self.transform(block, from: index * 8, by: 1) }
                                let corner = row * 8 * across + column * 8
                                for y in 0..<8 {
                                    for x in 0..<8 {
                                        samples[corner + y * across + x] = UInt8(min(max(block[y * 8 + x] + 128.5, 0), 255))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        return (across, down, samples)
    }

    /// The inverse cosine transform of eight values, by Arai, Agui and
    /// Nakajima's way, whose scaling is in the factors already.
    @inline(__always)
    private static func transform(_ v: UnsafeMutableBufferPointer<Float>, from start: Int, by step: Int) {
        @inline(__always) func at(_ index: Int) -> Int { start + index * step }
        let sum04 = v[at(0)] + v[at(4)], difference04 = v[at(0)] - v[at(4)]
        let sum26 = v[at(2)] + v[at(6)]
        let turned26 = (v[at(2)] - v[at(6)]) * 1.414213562 - sum26
        let a0 = sum04 + sum26, a3 = sum04 - sum26, a1 = difference04 + turned26, a2 = difference04 - turned26

        let z13 = v[at(5)] + v[at(3)], z10 = v[at(5)] - v[at(3)]
        let z11 = v[at(1)] + v[at(7)], z12 = v[at(1)] - v[at(7)]
        let b7 = z11 + z13
        let z5 = (z10 + z12) * 1.847759065
        let b6 = z5 - z10 * 2.613125930 - b7
        let b5 = (z11 - z13) * 1.414213562 - b6
        let b4 = z5 - z12 * 1.082392200 - b5

        v[at(0)] = a0 + b7
        v[at(7)] = a0 - b7
        v[at(1)] = a1 + b6
        v[at(6)] = a1 - b6
        v[at(2)] = a2 + b5
        v[at(5)] = a2 - b5
        v[at(3)] = a3 + b4
        v[at(4)] = a3 - b4
    }

    private func picture(isReduced: Bool) -> (width: Int, height: Int, pixels: [UInt8]) {
        let planes = components.map { samples(of: $0, isReduced: isReduced) }
        let reduction = isReduced ? 8 : 1
        let width = (self.width + reduction - 1) / reduction, height = (self.height + reduction - 1) / reduction
        // Turned a quarter, it's as wide as it was high.
        let isTurned = orientation >= 5
        let outWidth = isTurned ? height : width, outHeight = isTurned ? width : height
        var pixels = [UInt8](repeating: 255, count: outWidth * outHeight * 4)
        let most = (across: mostAcross, down: mostDown)
        pixels.withUnsafeMutableBufferPointer { pixels in
            var rows = [[Int]](repeating: [Int](repeating: 0, count: width), count: planes.count)
            for y in 0..<height {
                for (index, plane) in planes.enumerated() {
                    let h = components[index].h, v = components[index].v
                    let start = min(y * v / most.down, plane.down - 1) * plane.across
                    plane.samples.withUnsafeBufferPointer { samples in
                        rows[index].withUnsafeMutableBufferPointer { row in
                            for x in 0..<width {
                                row[x] = Int(samples[start + (h == most.across ? x : x * h / most.across)])
                            }
                        }
                    }
                }
                for x in 0..<width {
                    let (left, top) = switch orientation {
                    case 2: (width - 1 - x, y)
                    case 3: (width - 1 - x, height - 1 - y)
                    case 4: (x, height - 1 - y)
                    case 5: (y, x)
                    case 6: (height - 1 - y, x)
                    case 7: (height - 1 - y, width - 1 - x)
                    case 8: (y, width - 1 - x)
                    default: (x, y)
                    }
                    let out = (top * outWidth + left) * 4
                    let first = rows[0][x]
                    if rows.count == 1 {
                        pixels[out] = UInt8(first)
                        pixels[out + 1] = UInt8(first)
                        pixels[out + 2] = UInt8(first)
                    } else if isRGB {
                        pixels[out] = UInt8(first)
                        pixels[out + 1] = UInt8(rows[1][x])
                        pixels[out + 2] = UInt8(rows[2][x])
                    } else {
                        // In 65536ths.
                        let blue = rows[1][x] - 128, red = rows[2][x] - 128
                        pixels[out] = UInt8(clamping: first + (91881 * red + 32768) >> 16)
                        pixels[out + 1] = UInt8(clamping: first - (22554 * blue + 46802 * red - 32768) >> 16)
                        pixels[out + 2] = UInt8(clamping: first + (116130 * blue + 32768) >> 16)
                    }
                }
            }
        }
        return (outWidth, outHeight, pixels)
    }

    /// Where each coefficient is in its block, in the order they come.
    private static let zigzag = [
        0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5,
        12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
        35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
        58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
    ]
}
