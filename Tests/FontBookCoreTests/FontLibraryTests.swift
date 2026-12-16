import FilesCore
import Foundation
import Testing
@testable import FontBookCore

/// A folder of its own for a test, removed afterwards.
private func withScratchFolder<Result>(_ body: (URL) throws -> Result) throws -> Result {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("FontLibraryTests-\(UUID().uuidString)", isDirectory: true)
        .resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try body(folder)
}

/// The user's fonts in a folder of a test's, with a trash of the test's.
private func userFonts(in folder: URL) -> UserFonts {
    let trash = Trash(directory: folder.appendingPathComponent("Trash", isDirectory: true))
    return UserFonts(folders: [
        folder.appendingPathComponent("data/fonts", isDirectory: true),
        folder.appendingPathComponent("home/.fonts", isDirectory: true),
    ]) { file in
        .trashed([Transfer(source: file, destination: try trash.trash(file))], trash)
    }
}

private func names(in folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
}

/// A library of files a test says are fonts: those that begin with "font".
private struct PretendLibrary: FontLibrary {

    let userFonts: UserFonts

    func faces() -> [FontFace] { [] }

    func faces(in file: URL) -> [FontFace] {
        guard let text = try? String(contentsOf: file, encoding: .utf8), text.hasPrefix("font") else { return [] }
        return [FontFace(id: .init(file: file), family: text, postScriptName: text)]
    }

    func reload() {}

    func changes() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}

@Suite struct InstallingTests {

    private func write(_ text: String, to url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func installsInTheFirstFolder() throws {
        try withScratchFolder { folder in
            let library = PretendLibrary(userFonts: userFonts(in: folder))
            let file = try write("font A", to: folder.appendingPathComponent("A.ttf"))
            let installed = try library.install([file])
            #expect(installed == [library.userFonts.folders[0].appendingPathComponent("A.ttf")])
            #expect(names(in: library.userFonts.folders[0]) == ["A.ttf"])
            #expect(FileManager.default.fileExists(atPath: file.path))
            // Again, and from where it's installed: nothing more.
            #expect(try library.install([file]) == installed)
            #expect(try library.install(installed) == installed)
            #expect(names(in: library.userFonts.folders[0]) == ["A.ttf"])
        }
    }

    @Test func anotherFontOfTheSameNameIsKeptBesideIt() throws {
        try withScratchFolder { folder in
            let library = PretendLibrary(userFonts: userFonts(in: folder))
            try library.install([
                write("font A", to: folder.appendingPathComponent("1/A.ttf")),
                write("font B", to: folder.appendingPathComponent("2/A.ttf")),
            ])
            #expect(names(in: library.userFonts.folders[0]) == ["A 2.ttf", "A.ttf"])
        }
    }

    @Test func installsAllOrNone() throws {
        try withScratchFolder { folder in
            let library = PretendLibrary(userFonts: userFonts(in: folder))
            let font = try write("font A", to: folder.appendingPathComponent("A.ttf"))
            let other = try write("text", to: folder.appendingPathComponent("B.txt"))
            #expect(throws: FontLibraryError.notAFont("B.txt")) {
                try library.install([font, other])
            }
            #expect(names(in: library.userFonts.folders[0]).isEmpty)
        }
    }

    @Test func installsTheFileALinkIsTo() throws {
        try withScratchFolder { folder in
            let library = PretendLibrary(userFonts: userFonts(in: folder))
            let file = try write("font A", to: folder.appendingPathComponent("A.ttf"))
            let link = folder.appendingPathComponent("Link.ttf")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
            let installed = try #require(try library.install([link]).first)
            try FileManager.default.removeItem(at: file)
            #expect(try String(contentsOf: installed, encoding: .utf8) == "font A")
        }
    }

    @Test func removesOnlyTheUsersFonts() throws {
        try withScratchFolder { folder in
            let library = PretendLibrary(userFonts: userFonts(in: folder))
            let file = try write("font A", to: folder.appendingPathComponent("A.ttf"))
            #expect(throws: FontLibraryError.notTheUsers("A.ttf")) { try library.remove(file) }
            let installed = try #require(try library.install([file]).first)
            try library.remove(installed)
            #expect(names(in: library.userFonts.folders[0]).isEmpty)
            #expect(names(in: folder.appendingPathComponent("Trash/files")) == ["A.ttf"])
            // A folder whose name only begins like the user's isn't theirs.
            #expect(!library.userFonts.contains(folder.appendingPathComponent("data/fonts-old/A.ttf")))
        }
    }

    @Test func findsDuplicates() throws {
        try withScratchFolder { folder in
            let library = PretendLibrary(userFonts: userFonts(in: folder))
            let faces = library.faces(in: try write("font A", to: folder.appendingPathComponent("A.ttf")))
            let same = FontFace(id: .init(file: URL(fileURLWithPath: "/x.ttf")), family: "X", postScriptName: "font A")
            let unnamed = FontFace(id: .init(file: URL(fileURLWithPath: "/y.ttf")), family: "Y")
            #expect(library.duplicates(of: faces, among: [same, unnamed] + faces) == [same])
        }
    }

    #if !os(macOS)
    @Test func theUsersFoldersAreWhereFontconfigLooks() {
        let home = URL(fileURLWithPath: "/home/someone", isDirectory: true)
        #expect(UserFonts.home(environment: [:], homeDirectory: home).folders.map(\.path)
            == ["/home/someone/.local/share/fonts", "/home/someone/.fonts"])
        #expect(UserFonts.home(environment: ["XDG_DATA_HOME": "/data"], homeDirectory: home).folders.map(\.path)
            == ["/data/fonts", "/home/someone/.fonts"])
        #expect(UserFonts.home(environment: ["HOME": "/elsewhere"], homeDirectory: home).folders.map(\.path)
            == ["/elsewhere/.local/share/fonts", "/elsewhere/.fonts"])
    }
    #endif
}

#if os(macOS) || (os(Linux) && Native)

/// The platform's library, with the fonts the system has.
@Suite struct SystemFontLibraryTests {

    private func library(_ folder: URL) -> any FontLibrary {
        #if os(macOS)
        CoreTextLibrary(userFonts: userFonts(in: folder))
        #else
        FontConfigLibrary(userFonts: userFonts(in: folder))
        #endif
    }

    /// A family with several faces that the system has.
    private static let family = ["DejaVu Sans", "Arial"]

    @Test func listsInstalledFaces() throws {
        let library = try #require(systemFontLibrary())
        let faces = library.faces()
        let family = try #require(
            FontFamily.families(of: faces).first { Self.family.contains($0.name) }, "Neither DejaVu nor Arial"
        )
        #expect(Set(faces.map(\.id)).count == faces.count)
        let regular = try #require(family.regularFace)
        #expect(regular.weight == 400)
        #expect(regular.width == 100)
        #expect(regular.slant == .upright)
        #expect(regular.format == "TrueType")
        #expect(regular.postScriptName != nil)
        #expect(regular.languages.contains("en"))
        #expect(regular.location != .file)
        #expect(regular.category == .sansSerif)
        #expect(!regular.isFixedWidth)
        #expect(faces.contains { ["DejaVu Sans Mono", "Courier New"].contains($0.family) && $0.isFixedWidth })
        #expect(family.faces.contains { $0.weight == 700 && $0.style == "Bold" })
    }

    @Test func readsAFileThatIsNotInstalled() throws {
        try withScratchFolder { folder in
            let library = library(folder)
            let installed = try #require(library.faces().first { Self.family.contains($0.family) && $0.weight == 400 })
            let copy = folder.appendingPathComponent("copy.ttf")
            try FileManager.default.copyItem(at: installed.file, to: copy)
            let face = try #require(library.faces(in: copy).first)
            #expect(face.file.path == copy.path)
            #expect(face.postScriptName == installed.postScriptName)
            #expect(face.location == .file)
            #expect(library.duplicates(of: [face], among: library.faces()).contains { $0.id == installed.id })
            // And what only the file says.
            let file = try #require(OpenTypeFile(contentsOf: copy)?.face(for: face))
            #expect(file.name(.postScriptName) == face.postScriptName)
            #expect(file.name(.copyright) != nil)
            #expect(file.characterRanges.contains { $0.contains(0x41) })

            try library.install([copy])
            #expect(library.faces(in: library.userFonts.folders[0].appendingPathComponent("copy.ttf")).first?.location == .user)
        }
    }

    @Test func otherFilesHaveNoFaces() throws {
        try withScratchFolder { folder in
            let library = library(folder)
            let file = folder.appendingPathComponent("text.ttf")
            try Data("Not a font.".utf8).write(to: file)
            #expect(library.faces(in: file).isEmpty)
            #expect(library.faces(in: folder.appendingPathComponent("none.ttf")).isEmpty)
            #expect(throws: FontLibraryError.notAFont("text.ttf")) { try library.install([file]) }
        }
    }
}

#endif

#if os(Linux) && Native

@Suite struct FontConfigSpacingTests {

    @Test func knowsFixedWidth() {
        #expect(FontConfigLibrary.isFixedWidth(spacing: 100))
        #expect(FontConfigLibrary.isFixedWidth(spacing: 90))
        #expect(!FontConfigLibrary.isFixedWidth(spacing: 0))
        #expect(!FontConfigLibrary.isFixedWidth(spacing: nil))
    }
}

/// Installs in the user's own font folder, and so runs only where the tests
/// are told it's theirs to use: in a container, or with `$XDG_DATA_HOME` set
/// to a scratch folder.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["FONT_BOOK_TESTS_INSTALL"] != nil))
struct FontConfigInstallingTests {

    @Test func seesFontsInstalledAndRemoved() async throws {
        let library = FontConfigLibrary()
        let font = try #require(library.faces().first { $0.family == "DejaVu Sans" && $0.location == .system })
        let changes = library.changes()
        let installed = try #require(try library.install([font.file]).first)
        // At once, without waiting for fontconfig's rescan interval.
        #expect(library.faces().contains { $0.file.path == installed.path && $0.location == .user })
        // And the watcher says so.
        for await _ in changes { break }
        try library.remove(installed)
        #expect(!library.faces().contains { $0.file.path == installed.path })
        #expect(library.faces().contains { $0.id == font.id })
    }
}

#endif
