import Foundation
import Testing
@testable import FontBookCore

@Suite struct FontDetailsTests {

    @Test func charactersLeaveOutWhatCannotBeSeen() {
        let characters = FontCharacters([0x00 ... 0x22, 0xA0 ... 0xA1, 0xAD ... 0xAD, 0xD800 ... 0xD801, 0xE000 ... 0xE000])
        #expect(characters.scalars.map(\.value) == [0x21, 0x22, 0xA1, 0xE000])
    }

    @Test func writesCodes() {
        #expect(FontCharacters.code(of: "A") == "U+0041")
        #expect(FontCharacters.code(of: "😀") == "U+1F600")
    }

    @Test func choosesTheSample() {
        let latin = FontCharacters([0x20 ... 0x7E])
        #expect(SampleText.text(own: "Hamburgefonts", characters: latin) == "Hamburgefonts")
        #expect(SampleText.text(own: nil, characters: latin) == SampleText.pangram)
        // Nothing known of the characters.
        #expect(SampleText.text(own: nil, characters: FontCharacters([])) == SampleText.pangram)
        #expect(SampleText.text(own: nil, characters: FontCharacters([0x21 ... 0x2F, 0x3B1 ... 0x3B3])) == "αβγ")
        #expect(SampleText.text(own: nil, characters: FontCharacters([0x2190 ... 0x2192])) == "←↑→")
    }

    @Test func samplesHaveNoLooseMarks() {
        #expect(SampleText.text(own: nil, characters: FontCharacters([0x0628 ... 0x0629, 0x064B ... 0x0650])) == "بة")
    }

    @Test func initialsAreInALanguageTheFontWrites() {
        #expect(SampleText.initials(languages: ["fr", "en"]) == "Ag")
        #expect(SampleText.initials(languages: ["ar", "EN"]) == "Ag")
        #expect(SampleText.initials(languages: ["zh-tw"]) == "永")
        #expect(SampleText.initials(languages: []) == nil)
    }

    @Test func knowsWhatNeedsShaping() {
        #expect(!SampleText.needsShaping("Zażółć αβγ 漢字 привет"))
        #expect(SampleText.needsShaping("abc العربية"))
        #expect(SampleText.needsShaping("हिन्दी"))
    }

    @Test func opensOnlyWebPages() {
        #expect(FontDetails.webURL("https://example.com/a")?.absoluteString == "https://example.com/a")
        #expect(FontDetails.webURL("www.example.com")?.absoluteString == "https://www.example.com")
        #expect(FontDetails.webURL("file:///etc/passwd") == nil)
        #expect(FontDetails.webURL("javascript://example.com") == nil)
        #expect(FontDetails.webURL("none") == nil)
        #expect(FontDetails.webURL(nil) == nil)
    }

    @Test func readsAFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("FontDetails-\(UUID().uuidString).ttf")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(FontMaker.font([
            FontMaker.name([.init(id: 9, text: "Someone"), .init(id: 14, text: "https://example.com/OFL")]),
            FontMaker.os2(),
            FontMaker.cmap(platform: 3, encoding: 1, FontMaker.segments([(0x20, 0x7E, 1)])),
        ])).write(to: file)
        let details = FontDetails(of: FontFace(id: .init(file: file), family: "Test"))
        #expect(details.designer == "Someone")
        #expect(details.licenseURL?.host == "example.com")
        #expect(details.embedding == .installable)
        #expect(details.characters.scalars.count == 94)
        #expect(details.sampleText == SampleText.pangram)
    }
}
