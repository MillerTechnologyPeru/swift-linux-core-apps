//
//  JPEGImageTests.swift
//  CoreApps
//

import Foundation
import Testing
@testable import FilesCore

/// A picture 40 by 24: its top 8 rows red and then, from the 16th column,
/// white, over blue and then green.
@Suite struct JPEGImageTests {

    private func color(_ image: JPEGImage, _ x: Int, _ y: Int) -> [Int] {
        (0..<4).map { Int(image.pixels[(y * image.width + x) * 4 + $0]) }
    }

    private func isNear(_ a: [Int], _ b: [Int], within limit: Int = 12) -> Bool {
        zip(a, b).allSatisfy { abs($0 - $1) <= limit }
    }

    private static let red = [220, 30, 30, 255], white = [250, 250, 250, 255]

    private static let blue = [30, 40, 200, 255], green = [20, 180, 60, 255]

    @Test(arguments: [plain, subsampled, progressive, restarting])
    func readsEachKind(_ data: Data) throws {
        let image = try #require(JPEGImage(data))
        #expect(image.width == 40 && image.height == 24)
        #expect(image.pixels.count == 40 * 24 * 4)
        #expect(isNear(color(image, 2, 2), Self.red))
        #expect(isNear(color(image, 38, 2), Self.white))
        #expect(isNear(color(image, 2, 21), Self.blue))
        #expect(isNear(color(image, 38, 21), Self.green))
    }

    @Test func readsAnEighth() throws {
        let image = try #require(JPEGImage(Self.progressive, isReduced: true))
        #expect(image.width == 5 && image.height == 3)
        #expect(isNear(color(image, 4, 2), Self.green))
    }

    @Test func turnsAsTheCameraWasHeld() throws {
        // Held so that what's on top came out at the left.
        let image = try #require(JPEGImage(Self.turned))
        #expect(image.width == 24 && image.height == 40)
        #expect(isNear(color(image, 21, 2), Self.red))
        #expect(isNear(color(image, 21, 38), Self.white))
        #expect(isNear(color(image, 2, 2), Self.blue))
        #expect(isNear(color(image, 2, 38), Self.green))
    }

    @Test func makesOneSmaller() throws {
        let image = try #require(JPEGImage(Self.plain))
        let small = image.fitting(20)
        #expect(small.width == 20 && small.height == 12)
        #expect(isNear(color(small, 19, 11), Self.green))
        #expect(image.fitting(40).width == 40)
    }

    @Test func damageIsNoPicture() {
        #expect(JPEGImage(Data()) == nil)
        #expect(JPEGImage(Data([0xFF, 0xD8, 0xFF])) == nil)
        #expect(JPEGImage(Data([0x89, 0x50, 0x4E, 0x47])) == nil)
        // Cut short or changed anywhere, reading it ends.
        for file in [Self.plain, Self.progressive, Self.restarting] {
            for end in stride(from: 0, to: file.count, by: 11) {
                _ = JPEGImage(file.prefix(end))
                var changed = file
                changed[end] ^= 0xFF
                _ = JPEGImage(changed, isReduced: true)
            }
        }
    }

    private static func data(_ text: String) -> Data {
        Data(base64Encoded: text, options: .ignoreUnknownCharacters)!
    }

    private static let plain = data("""
        /9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkMEQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJC
        IeJBweHx7/2wBDAQUFBQcGBw4ICA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh7/wAARCAAY
        ACgDAREAAhEBAxEB/8QAFgABAQEAAAAAAAAAAAAAAAAAAAcJ/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/EABgBAQEBAQEAAAAAAAAAAAAAAAAIBw
        YF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AnrjFMANBXZpnAAZjqDeEAsqR2WAAI0rhqYCypHZYAA//2Q==
        """)

    private static let subsampled = data("""
        /9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkMEQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJC
        IeJBweHx7/2wBDAQUFBQcGBw4ICA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh7/wAARCAAY
        ACgDASIAAhEBAxEB/8QAGAABAAMBAAAAAAAAAAAAAAAAAAYHCAn/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAGAEAAwEBAAAAAAAAAAAAAAAAAA
        YHCAX/xAAeEQABAgcBAAAAAAAAAAAAAAAAouIVFhdiY2Sh4f/aAAwDAQACEQMRAD8Ar0QwNFLNpDx+qlqrYdOBiwT2MWd8ITOeFTTaYxYCMWd8
        Cc8KmlNANOnbLlAZHJYAAB//2Q==
        """)

    private static let progressive = data("""
        /9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkMEQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJC
        IeJBweHx7/2wBDAQUFBQcGBw4ICA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh7/wgARCAAY
        ACgDASIAAhEBAxEB/8QAGAABAAMBAAAAAAAAAAAAAAAAAAUGBwj/xAAYAQADAQEAAAAAAAAAAAAAAAAABQYHBP/aAAwDAQACEAMQAAABryFNH/
        TjFk9CbSxYFMGndtzGRywB/8QAFBABAAAAAAAAAAAAAAAAAAAAMP/aAAgBAQABBQJ//8QAGxEAAQQDAAAAAAAAAAAAAAAAoQAVYuEWIGP/2gAI
        AQMBAT8BynkaTzA0nmBrT//EABsRAAIBBQAAAAAAAAAAAAAAAAAUYRYgY6Hh/9oACAECAQE/AaWy66OQORZ//8QAFBABAAAAAAAAAAAAAAAAAA
        AAMP/aAAgBAQAGPwJ//8QAFBABAAAAAAAAAAAAAAAAAAAAMP/aAAgBAQABPyF//9oADAMBAAIAAwAAABAzDD8IL//EABQRAQAAAAAAAAAAAAAA
        AAAAACD/2gAIAQMBAT8QRxH/xAAYEQADAQEAAAAAAAAAAAAAAAAAEeHwIP/aAAgBAgEBPxAvLhlzj//EABQQAQAAAAAAAAAAAAAAAAAAADD/2g
        AIAQEAAT8Qf//Z
        """)

    private static let restarting = data("""
        /9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkMEQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJC
        IeJBweHx7/2wBDAQUFBQcGBw4ICA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh7/wAARCAAY
        ACgDASIAAhEBAxEB/8QAGAABAQEBAQAAAAAAAAAAAAAAAAgFBwb/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFwEBAQEBAAAAAAAAAAAAAAAABg
        UHCP/EAB4RAAECBwEAAAAAAAAAAAAAAACi4hUWF2JjZKHh/90ABAAB/9oADAMBAAIRAxEAPwDno8YFFLNpDx9VLVWw/9CwxFgixizvgHnPCpp/
        /9GwxFgixizvgHnPCpp//9LhQDoMhH//088AKMPP/9TPACjDz//Z
        """)

    private static let turned = data("""
        /9j/4QAiRXhpZgAASUkqAAgAAAABABIBAwABAAAABgAAAAAAAAD/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw
        8LCwkMEQ8SEhEPERETFhwXExQaFRERGCEYGh0dHx8fExciJCIeJBweHx7/2wBDAQUFBQcGBw4ICA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4e
        Hh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh7/wAARCAAYACgDAREAAhEBAxEB/8QAFgABAQEAAAAAAAAAAAAAAAAAAAcJ/8QAFBABAAAAAA
        AAAAAAAAAAAAAAAP/EABgBAQEBAQEAAAAAAAAAAAAAAAAIBwYF/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AnrjFMANBXZpn
        AAZjqDeEAsqR2WAAI0rhqYCypHZYAA//2Q==
        """)
}
