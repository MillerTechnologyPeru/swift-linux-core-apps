import Foundation
import Testing
@testable import FontBookCore

@Suite struct FontCategoryTests {

    private func category(familyClass: Int = 0, panose: [UInt8] = []) throws -> FontCategory? {
        let font = FontMaker.font([FontMaker.os2(familyClass: familyClass, panose: panose)])
        return try #require(OpenTypeFile(data: Data(font))?.faces.first).category
    }

    @Test func readsTheFamilyClass() throws {
        #expect(try category(familyClass: 0x0102) == .serif)
        #expect(try category(familyClass: 0x0700) == .serif)
        #expect(try category(familyClass: 0x0805) == .sansSerif)
        #expect(try category(familyClass: 0x0900) == .display)
        #expect(try category(familyClass: 0x0A00) == .script)
        #expect(try category(familyClass: 0x0C00) == .symbol)
        // It counts before what PANOSE says of text.
        #expect(try category(familyClass: 0x0800, panose: [2, 2]) == .sansSerif)
        // But not of fonts that aren't for text.
        #expect(try category(familyClass: 0x0804, panose: [3, 5]) == .script)
        #expect(try category(familyClass: 0x0403, panose: [4]) == .display)
        #expect(try category(familyClass: 0x0805, panose: [5]) == .symbol)
    }

    @Test func readsPanoseWhereThereIsNoClass() throws {
        #expect(try category(panose: [2, 6]) == .serif)
        #expect(try category(panose: [2, 11]) == .sansSerif)
        #expect(try category(panose: [3]) == .script)
        #expect(try category(panose: [4]) == .display)
        #expect(try category(panose: [5]) == .symbol)
        // Latin text whose serifs aren't said.
        #expect(try category(panose: [2, 0]) == nil)
        #expect(try category() == nil)
    }

    @Test func aFontWithoutTheTableHasNone() throws {
        let font = FontMaker.font([FontMaker.name([])])
        #expect(try #require(OpenTypeFile(data: Data(font))?.faces.first).category == nil)
    }

    @Test func readsNames() {
        #expect(FontCategory(familyName: "Noto Sans Mono") == .sansSerif)
        #expect(FontCategory(familyName: "MS Sans Serif") == .sansSerif)
        #expect(FontCategory(familyName: "DejaVu Serif") == .serif)
        #expect(FontCategory.isOfSymbols(familyName: "Noto Color Emoji"))
        #expect(FontCategory.isOfSymbols(familyName: "Symbol"))
        #expect(!FontCategory.isOfSymbols(familyName: "Symbola"))
        // Only whole words: "Sansa" isn't sans.
        #expect(FontCategory(familyName: "Sansa") == nil)
    }

    /// Describes faces of a file with the fonts given, one each.
    private func describe(
        _ fonts: [[(tag: String, bytes: [UInt8])]], _ faces: (URL) -> [FontFace]
    ) throws -> [FontFace] {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("FontCategoryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Set.ttc")
        try Data(FontMaker.collection(fonts)).write(to: file)
        return faces(file).describedByFiles()
    }

    @Test func categorizesTheFacesOfFiles() throws {
        let faces = try describe([
            [FontMaker.os2(panose: [2, 2])], [FontMaker.os2(panose: [3])], [FontMaker.os2()],
            [FontMaker.os2(panose: [2, 11])],
        ]) { file in
            [
                FontFace(id: .init(file: file, index: 0), family: "One Sans"),
                FontFace(id: .init(file: file, index: 1), family: "Two"),
                FontFace(id: .init(file: file, index: 2), family: "Three Sans"),
                FontFace(id: .init(file: file, index: 3), family: "Three Sans Symbols"),
                FontFace(id: .init(file: URL(fileURLWithPath: "/nonexistent/font.ttf")), family: "Four"),
            ]
        }
        // The file counts before the name, but for symbols.
        #expect(faces.map(\.category) == [.serif, .script, .sansSerif, .symbol, nil])
    }

    @Test func findsFixedWidthInFiles() throws {
        let fixed = [FontMaker.post(isFixedPitch: true)]
        let faces = try describe([fixed, [FontMaker.os2()], [FontMaker.os2()], fixed, fixed]) { file in
            [
                FontFace(id: .init(file: file, index: 0), family: "Code", languages: ["en"]),
                // Found by the platform, which is enough.
                FontFace(id: .init(file: file, index: 1), family: "Measured", isFixedWidth: true),
                FontFace(id: .init(file: file, index: 2), family: "Plain"),
                // Pictures, by name or by language.
                FontFace(id: .init(file: file, index: 3), family: "Emoji", isFixedWidth: true),
                FontFace(id: .init(file: file, index: 4), family: "Faces", isFixedWidth: true, languages: ["und-zsye"]),
            ]
        }
        #expect(faces.map(\.isFixedWidth) == [true, true, false, false, false])
    }
}

@Suite struct FontFilterTests {

    private func face(
        _ family: String, _ category: FontCategory?, isFixedWidth: Bool = false, weight: Int = 400
    ) -> FontFace {
        FontFace(
            id: .init(file: URL(fileURLWithPath: "/fonts/\(family)-\(weight).ttf")), family: family,
            weight: weight, category: category, isFixedWidth: isFixedWidth
        )
    }

    private func found(_ filter: FontFilter) -> [String] {
        filter.filter(FontFamily.families(of: [
            face("Code", .sansSerif, isFixedWidth: true),
            face("Plain", .sansSerif),
            // Its maker says otherwise of the bold.
            face("Plain", .display, weight: 700),
            face("Slab", .serif, isFixedWidth: true),
            // Its regular says nothing, and the nearest to it counts.
            face("Quiet", nil),
            face("Quiet", .serif, weight: 500),
            face("Quiet", .display, weight: 900),
            face("Unknown", nil),
        ])).map(\.name)
    }

    @Test func nothingListsEverything() {
        #expect(FontFilter().isEmpty)
        #expect(found(FontFilter()) == ["Code", "Plain", "Quiet", "Slab", "Unknown"])
    }

    @Test func listsACategory() {
        #expect(found(FontFilter(category: .sansSerif)) == ["Code", "Plain"])
        #expect(found(FontFilter(category: .serif)) == ["Quiet", "Slab"])
        #expect(found(FontFilter(category: .display)).isEmpty)
    }

    @Test func listsFixedWidth() {
        #expect(found(FontFilter(isFixedWidth: true)) == ["Code", "Slab"])
        #expect(found(FontFilter(category: .serif, isFixedWidth: true)) == ["Slab"])
    }

    @Test func keepsAFamilyWhole() {
        let family = FontFamily(name: "Plain", faces: [face("Plain", .sansSerif), face("Plain", .display, weight: 700)])
        #expect(FontFilter(category: .sansSerif).filter([family]) == [family])
    }
}
