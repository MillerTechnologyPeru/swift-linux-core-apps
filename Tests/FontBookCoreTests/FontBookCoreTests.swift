import Foundation
import Testing
@testable import FontBookCore

private func face(
    _ family: String, _ style: String = "Regular", weight: Int = 400, width: Int = 100,
    slant: FontFace.Slant = .upright, postScriptName: String? = nil, file: String? = nil,
    format: String? = nil, languages: [String] = []
) -> FontFace {
    FontFace(
        id: .init(file: URL(fileURLWithPath: file ?? "/fonts/\(family)-\(style).ttf")),
        family: family, style: style, postScriptName: postScriptName,
        weight: weight, width: width, slant: slant, format: format, languages: languages
    )
}

@Suite struct FontFamilyTests {

    @Test func groupsFacesByFamily() {
        let families = FontFamily.families(of: [
            face("zeta"), face("Alpha", "Bold", weight: 700), face("Alpha 10"), face("Alpha 9"), face("Alpha"),
        ])
        #expect(families.map(\.name) == ["Alpha", "Alpha 9", "Alpha 10", "zeta"])
        #expect(families[0].faces.map(\.style) == ["Regular", "Bold"])
    }

    @Test func sortsFacesByWidthThenWeightThenSlant() {
        let family = FontFamily(name: "Sans", faces: [
            face("Sans", "Expanded", width: 125),
            face("Sans", "Bold Italic", weight: 700, slant: .italic),
            face("Sans", "Condensed", width: 75),
            face("Sans", "Italic", slant: .italic),
            face("Sans", "Bold", weight: 700),
            face("Sans", "Regular"),
            face("Sans", "Light", weight: 300),
        ])
        #expect(family.faces.map(\.style) == [
            "Light", "Regular", "Italic", "Bold", "Bold Italic", "Condensed", "Expanded",
        ])
        #expect(family.regularFace?.style == "Regular")
    }

    @Test func theNearestToRegularStandsForTheFamily() {
        let family = FontFamily(name: "Odd", faces: [
            face("Odd", "Italic", slant: .italic), face("Odd", "Black", weight: 900), face("Odd", "Medium", weight: 500),
        ])
        #expect(family.regularFace?.style == "Medium")
        #expect(FontFamily(name: "None", faces: []).regularFace == nil)
        // Before the same font of an older kind.
        let both = FontFamily(name: "Old", faces: [
            face("Old", file: "/a.pfb", format: "Type 1"), face("Old", file: "/b.otf", format: "CFF"),
        ])
        #expect(both.regularFace?.format == "CFF")
    }
}

@Suite struct FontSearchTests {

    private let families = FontFamily.families(of: [
        face("DejaVu Sans", format: "TrueType", languages: ["en", "el"]),
        face("DejaVu Sans", "Bold", weight: 700, format: "TrueType", languages: ["en", "el"]),
        face("Garamond", format: "CFF", languages: ["en", "sa"]),
        face("Ming", format: "CFF", languages: ["zh-tw"]),
    ])

    private func found(_ query: String) -> [String] {
        let search = FontSearch(query, among: families.flatMap(\.faces), locale: Locale(identifier: "de"))
        return search.filter(families).flatMap(\.faces).map(\.fullName)
    }

    @Test func nothingFindsEverything() {
        #expect(found("  ").count == 4)
    }

    @Test func everyWordCounts() {
        #expect(found("dejavu BOLD") == ["DejaVu Sans Bold"])
        #expect(found("déjà") == ["DejaVu Sans Regular", "DejaVu Sans Bold"])
        #expect(found("garamond bold").isEmpty)
        #expect(found("cff") == ["Garamond Regular", "Ming Regular"])
    }

    @Test func findsLanguagesByName() {
        #expect(found("greek bold") == ["DejaVu Sans Bold"])
        #expect(found("Chinese") == ["Ming Regular"])
        // In the user's language too.
        #expect(found("Griechisch").count == 2)
        // Only whole names: "sans" isn't Sanskrit.
        #expect(found("sans").count == 2)
        #expect(found("sanskrit") == ["Garamond Regular"])
    }
}

@Suite struct FontWeightScaleTests {

    @Test func convertsWeights() {
        #expect(FontWeightScale.openType(fontconfig: 80) == 400)
        #expect(FontWeightScale.openType(fontconfig: 200) == 700)
        #expect(FontWeightScale.openType(fontconfig: 190) == 650)
        #expect(FontWeightScale.openType(fontconfig: -5) == 100)
        #expect(FontWeightScale.openType(fontconfig: 999) == 1000)
        #expect(FontWeightScale.openType(coreText: 0) == 400)
        #expect(FontWeightScale.openType(coreText: 0.4) == 700)
        #expect(FontWeightScale.openType(coreText: -1) == 100)
    }
}
