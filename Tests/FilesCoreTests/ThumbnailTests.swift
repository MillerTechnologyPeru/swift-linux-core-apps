import Foundation
import Testing
@testable import FilesCore

@Suite struct ThumbnailTests {

    @Test func md5MatchesTheRFCsExamples() {
        #expect(MD5.hexDigest(of: []) == "d41d8cd98f00b204e9800998ecf8427e")
        #expect(MD5.hexDigest(of: Array("abc".utf8)) == "900150983cd24fb0d6963f7d28e17f72")
        #expect(MD5.hexDigest(of: Array("message digest".utf8)) == "f96b697d7cb7938d525a2f31aaf161d0")
        // Longer than a block.
        let long = "12345678901234567890123456789012345678901234567890123456789012345678901234567890"
        #expect(MD5.hexDigest(of: Array(long.utf8)) == "57edf4a22be3c955ac49da2e2107b67a")
    }

    @Test func aFilesURIEscapesWhatAURICantHold() {
        #expect(Thumbnails.uri(for: URL(fileURLWithPath: "/home/jens/photos/me.png")) == "file:///home/jens/photos/me.png")
        #expect(Thumbnails.uri(for: URL(fileURLWithPath: "/home/user/My Pictures/50% off #1.jpg"))
            == "file:///home/user/My%20Pictures/50%25%20off%20%231.jpg")
    }

    /// The specification's own example.
    @Test func aThumbnailIsNamedByItsURIsDigest() {
        #expect(Thumbnails.cacheName(for: URL(fileURLWithPath: "/home/jens/photos/me.png")) == "c6ee772d9e49320e97ec29a7eb5b1697.png")
    }

    @Test func theCacheIsUnderTheCacheHome() {
        let home = URL(fileURLWithPath: "/home/user", isDirectory: true)
        #expect(Thumbnails.cacheDirectory(environment: [:], home: home).path == "/home/user/.cache/thumbnails")
        #expect(Thumbnails.cacheDirectory(environment: ["XDG_CACHE_HOME": "/var/cache/user"], home: home).path == "/var/cache/user/thumbnails")
        // A relative path isn't one the specification allows.
        #expect(Thumbnails.cacheDirectory(environment: ["XDG_CACHE_HOME": "cache"], home: home).path == "/home/user/.cache/thumbnails")
    }

    @Test func onlySmallImagesInKnownFormatsAreDrawnFromTheirFiles() {
        let png = FileItem(url: URL(fileURLWithPath: "/a/b.PNG"), name: "b.PNG", kind: .image, size: 1000)
        let jpeg = FileItem(url: URL(fileURLWithPath: "/a/b.jpg"), name: "b.jpg", kind: .image, size: 1000)
        let huge = FileItem(url: URL(fileURLWithPath: "/a/c.png"), name: "c.png", kind: .image, size: Thumbnails.byteLimit + 1)
        let text = FileItem(url: URL(fileURLWithPath: "/a/d.png"), name: "d.png", kind: .text, size: 10)
        #expect(Thumbnails.drawsFile(png, formats: ["png"]))
        #expect(!Thumbnails.drawsFile(jpeg, formats: ["png"]))
        #expect(Thumbnails.drawsFile(jpeg, formats: ["png", "jpg"]))
        #expect(!Thumbnails.drawsFile(huge, formats: ["png"]))
        #expect(!Thumbnails.drawsFile(text, formats: ["png"]))
    }

    @Test func aThumbnailComesFromTheFileOrTheCache() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("thumbnail-tests-\(UUID().uuidString)", isDirectory: true)
        let cache = folder.appendingPathComponent("cache", isDirectory: true)
        let normal = cache.appendingPathComponent("normal", isDirectory: true)
        try FileManager.default.createDirectory(at: normal, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
        let now = Date()

        // A PNG is its own picture.
        let picture = folder.appendingPathComponent("picture.png")
        try png.write(to: picture)
        let pictureItem = FileItem(url: picture, name: "picture.png", kind: .image, size: Int64(png.count), modified: now)
        #expect(Thumbnails.data(for: pictureItem, formats: ["png"], cacheDirectory: cache) == png)

        // A video has one only once the cache does.
        let video = folder.appendingPathComponent("film.mp4")
        try Data([0, 1, 2]).write(to: video)
        let videoItem = FileItem(url: video, name: "film.mp4", kind: .video, size: 3, modified: now.addingTimeInterval(-60))
        #expect(Thumbnails.data(for: videoItem, formats: ["png"], cacheDirectory: cache) == nil)
        let cached = normal.appendingPathComponent(Thumbnails.cacheName(for: video))
        try png.write(to: cached)
        #expect(Thumbnails.data(for: videoItem, formats: ["png"], cacheDirectory: cache) == png)

        // A thumbnail older than the file is of what the file was.
        var changed = videoItem
        changed.modified = now.addingTimeInterval(3600)
        #expect(Thumbnails.data(for: changed, formats: ["png"], cacheDirectory: cache) == nil)

        // What isn't a PNG isn't a thumbnail.
        try Data([1, 2, 3]).write(to: cached)
        #expect(Thumbnails.data(for: videoItem, formats: ["png"], cacheDirectory: cache) == nil)

        // A folder has none.
        let folderItem = FileItem(url: folder, name: "folder", kind: .folder)
        #expect(Thumbnails.data(for: folderItem, formats: ["png"], cacheDirectory: cache) == nil)
    }
}
