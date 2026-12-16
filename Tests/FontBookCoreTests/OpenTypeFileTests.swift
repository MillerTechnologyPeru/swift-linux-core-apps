import Foundation
import Testing
@testable import FontBookCore

@Suite struct OpenTypeFileTests {

    private func face(_ tables: [(tag: String, bytes: [UInt8])]) throws -> OpenTypeFace {
        try #require(OpenTypeFile(data: Data(FontMaker.font(tables)))?.faces.first)
    }

    @Test func readsNames() throws {
        let face = try face([FontMaker.name([
            .init(id: 0, text: "© 2026 Someone"),
            .init(id: 9, text: "Zoë Type"),
            .init(id: 13, text: "SIL Open Font License"),
            .init(id: 14, text: " https://example.com/license "),
        ])])
        #expect(face.name(.copyright) == "© 2026 Someone")
        #expect(face.name(.designer) == "Zoë Type")
        #expect(face.name(.license) == "SIL Open Font License")
        #expect(face.name(.licenseURL) == "https://example.com/license")
        #expect(face.name(.sampleText) == nil)
    }

    @Test func prefersEnglishNames() throws {
        let face = try face([FontMaker.name([
            .init(id: 1, text: "Mac Schrift", isMac: true),
            .init(id: 1, text: "書体", language: 0x0411),
            .init(id: 1, text: "Typeface", language: 0x0809),
            .init(id: 1, text: "Font"),
            .init(id: 2, text: "標準", language: 0x0411),
            .init(id: 4, text: "Café", language: 0, isMac: true),
        ])])
        #expect(face.name(.family) == "Font")
        // Its only language, where it isn't in English.
        #expect(face.name(.style) == "標準")
        #expect(face.name(.fullName) == "Café")
    }

    @Test func readsEmbeddingAndVendor() throws {
        #expect(try face([FontMaker.os2()]).embedding == .installable)
        #expect(try face([FontMaker.os2(type: 2)]).embedding == .restricted)
        #expect(try face([FontMaker.os2(type: 4)]).embedding == .previewAndPrint)
        #expect(try face([FontMaker.os2(type: 8)]).embedding == .editable)
        // The least restrictive counts.
        #expect(try face([FontMaker.os2(type: 0xA)]).embedding == .editable)
        let face = try face([FontMaker.os2(weight: 700, vendor: "AB  ")])
        #expect(face.vendor == "AB")
        #expect(face.weightClass == 700)
        #expect(try self.face([FontMaker.name([])]).embedding == nil)
    }

    @Test func readsFixedWidth() throws {
        #expect(try face([FontMaker.post(isFixedPitch: true)]).isFixedWidth)
        #expect(try !face([FontMaker.post(isFixedPitch: false), FontMaker.os2()]).isFixedWidth)
        #expect(try face([FontMaker.os2(panose: [2, 11, 5, 9])]).isFixedWidth)
        #expect(try face([FontMaker.os2(panose: [0, 0, 0, 9])]).isFixedWidth)
        #expect(try !face([FontMaker.os2(panose: [2, 11, 5, 4])]).isFixedWidth)
        // The digit is something else where the font isn't for text.
        #expect(try !face([FontMaker.os2(panose: [4, 0, 0, 9])]).isFixedWidth)
    }

    @Test func readsAxesAndInstances() throws {
        var fvar = FontMaker.uint32(0x0001_0000) + FontMaker.uint16(16) + FontMaker.uint16(2)
        fvar += FontMaker.uint16(2) + FontMaker.uint16(20) + FontMaker.uint16(2) + FontMaker.uint16(12)
        fvar += Array("wght".utf8) + FontMaker.fixed(100) + FontMaker.fixed(400) + FontMaker.fixed(900)
        fvar += FontMaker.uint16(0) + FontMaker.uint16(256)
        fvar += Array("slnt".utf8) + FontMaker.fixed(-12.5) + FontMaker.fixed(0) + FontMaker.fixed(0)
        fvar += FontMaker.uint16(1) + FontMaker.uint16(999)
        fvar += FontMaker.uint16(257) + FontMaker.uint16(0) + FontMaker.fixed(300) + FontMaker.fixed(0)
        fvar += FontMaker.uint16(258) + FontMaker.uint16(0) + FontMaker.fixed(700) + FontMaker.fixed(-12.5)
        let face = try face([
            ("fvar", fvar),
            FontMaker.name([
                .init(id: 256, text: "Weight"), .init(id: 257, text: "Light"), .init(id: 258, text: "Bold Italic"),
            ]),
        ])
        #expect(face.axes == [
            .init(tag: "wght", name: "Weight", range: 100 ... 900, defaultValue: 400, isHidden: false),
            .init(tag: "slnt", name: "slnt", range: -12.5 ... 0, defaultValue: 0, isHidden: true),
        ])
        #expect(face.namedInstances == [
            .init(name: "Light", coordinates: [300, 0]),
            .init(name: "Bold Italic", coordinates: [700, -12.5]),
        ])
    }

    @Test func fontsThatDoNotVaryHaveNoAxes() throws {
        let face = try face([FontMaker.os2()])
        #expect(face.axes.isEmpty)
        #expect(face.namedInstances.isEmpty)
    }

    @Test func readsCharactersFromSegments() throws {
        // 0x43's glyph would be 0, which is none.
        let map = FontMaker.segments([(0x20, 0x22, 1), (0x23, 0x24, 5), (0x43, 0x45, 0x10000 - 0x43)])
        let face = try face([FontMaker.cmap(platform: 3, encoding: 1, map)])
        #expect(face.characterRanges == [0x20 ... 0x24, 0x44 ... 0x45])
    }

    @Test func readsCharactersFromGroups() throws {
        let map = FontMaker.groups([(0x41, 0x5A, 1), (0x5B, 0x5C, 40), (0x1F600, 0x1F610, 60)])
        let face = try face([FontMaker.cmap(platform: 3, encoding: 10, map)])
        #expect(face.characterRanges == [0x41 ... 0x5C, 0x1F600 ... 0x1F610])
    }

    @Test func skipsDamagedGroups() throws {
        let map = FontMaker.groups([(0x41, 0x5A, 1), (0x50, 0x60, 9), (0x70, 0x60, 9), (0x80, 0xFFFF_FFFF, 9)])
        let face = try face([FontMaker.cmap(platform: 3, encoding: 10, map)])
        #expect(face.characterRanges == [0x41 ... 0x5A])
    }

    @Test func readsTheFacesOfACollection() throws {
        let data = Data(FontMaker.collection([
            [FontMaker.name([.init(id: 6, text: "Set-One")])],
            [FontMaker.name([.init(id: 6, text: "Set-Two")])],
        ]))
        let file = try #require(OpenTypeFile(data: data))
        #expect(file.faces.map { $0.name(.postScriptName) } == ["Set-One", "Set-Two"])
        let url = URL(fileURLWithPath: "/fonts/Set.ttc")
        // By name first, and by index where that says nothing.
        let named = FontFace(id: .init(file: url, index: 0), family: "Set", postScriptName: "Set-Two")
        #expect(file.face(for: named)?.name(.postScriptName) == "Set-Two")
        let unnamed = FontFace(id: .init(file: url, index: 1), family: "Set")
        #expect(file.face(for: unnamed)?.name(.postScriptName) == "Set-Two")
    }

    @Test func otherFilesAreNotFonts() {
        #expect(OpenTypeFile(data: Data()) == nil)
        #expect(OpenTypeFile(data: Data("Not a font at all.".utf8)) == nil)
        #expect(OpenTypeFile(contentsOf: URL(fileURLWithPath: "/nonexistent/font.ttf")) == nil)
    }

    /// Reads everything of a font, for what doesn't end the test.
    private func readAll(_ data: Data) {
        for face in OpenTypeFile(data: data)?.faces ?? [] {
            for id in UInt16(0) ... 19 { _ = face.name(.init(rawValue: id)) }
            _ = (face.embedding, face.vendor, face.weightClass, face.category, face.isFixedWidth, face.axes, face.namedInstances, face.characterRanges)
        }
    }

    @Test func damagedFontsAreNoTrouble() {
        let font = FontMaker.collection([[
            FontMaker.name([.init(id: 1, text: "Font")]),
            FontMaker.os2(),
            FontMaker.post(isFixedPitch: false),
            FontMaker.cmap(platform: 3, encoding: 1, FontMaker.segments([(0x20, 0x7E, 1)])),
            ("fvar", FontMaker.uint32(0x0001_0000) + FontMaker.uint16(16) + FontMaker.uint16(2)
                + FontMaker.uint16(1) + FontMaker.uint16(20) + FontMaker.uint16(1) + FontMaker.uint16(8)
                + [UInt8](repeating: 1, count: 28)),
        ]])
        for length in 0 ..< font.count {
            readAll(Data(font.prefix(length)))
        }
        for index in font.indices {
            for value: UInt8 in [0x00, 0x7F, 0x80, 0xFF] {
                var damaged = font
                damaged[index] = value
                readAll(Data(damaged))
            }
        }
    }
}
