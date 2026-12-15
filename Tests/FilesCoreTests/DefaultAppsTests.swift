import Foundation
import Testing
@testable import FilesCore

@Suite struct DefaultAppsTests {

    private func app(_ id: String, _ types: String, exec: String = "run %U") -> Application {
        Application(
            id: id, contents: "[Desktop Entry]\nType=Application\nName=\(id)\nExec=\(exec)\nMimeType=\(types)\n",
            file: URL(fileURLWithPath: "/usr/share/applications/\(id).desktop"), languages: []
        )!
    }

    /// A database with a few types.
    private func types(in folder: ApplicationsTests.Folder) throws -> FileTypes {
        try folder.write("globs2", in: "mime", contents: """
            # weight, type, pattern
            50:application/gzip:*.gz
            50:application/x-compressed-tar:*.tar.gz
            50:application/json:*.json
            50:text/x-swift:*.swift
            50:text/x-makefile:makefile
            50:application/x-old:*.mov
            60:video/quicktime:*.mov
            10:text/x-readme:readme*
            """)
        try folder.write("subclasses", in: "mime", contents: """
            application/json application/javascript
            application/javascript text/plain
            application/x-compressed-tar application/gzip
            """)
        return FileTypes(folders: [folder.folder("mime")])
    }

    @Test func typesFromNames() throws {
        let folder = ApplicationsTests.Folder()
        let types = try types(in: folder)
        #expect(types.type(named: "a.tar.gz") == "application/x-compressed-tar")
        #expect(types.type(named: "a.b.GZ") == "application/gzip")
        #expect(types.type(named: "makefile") == "text/x-makefile")
        #expect(types.type(named: "readme.first") == "text/x-readme")
        #expect(types.type(named: "clip.mov") == "video/quicktime")
        #expect(types.type(named: "photo.jpeg") == "image/jpeg")
        #expect(types.type(named: "unknown") == nil)
        #expect(types.ancestors(of: "application/json") == ["application/javascript", "text/plain"])
        #expect(types.ancestors(of: "text/x-swift") == ["text/plain"])
        #expect(types.ancestors(of: "image/png") == [])
    }

    @Test func typesFromWhatsInThem() throws {
        let folder = ApplicationsTests.Folder()
        let types = try types(in: folder)
        try folder.write("notes", in: "files", contents: "Café")
        try Data([0, 1, 2]).write(to: folder.folder("files").appendingPathComponent("data"))
        #expect(types.type(of: folder.folder("files").appendingPathComponent("notes")) == "text/plain")
        #expect(types.type(of: folder.folder("files").appendingPathComponent("data")) == FileTypes.unknown)
        #expect(types.type(of: folder.folder("files")) == FileTypes.folder)
        // Cut within a character.
        #expect(FileTypes.isText(Data("é".utf8).dropLast()))
    }

    @Test func choosesByTheLists() throws {
        let folder = ApplicationsTests.Folder()
        let apps = [app("editor", "text/plain;"), app("code", "text/plain;application/json;"), app("web", "x-scheme-handler/http;"), app("other", "")]
        let user = AssociationList("""
            [Added Associations]
            application/json=other.desktop;

            [Default Applications]
            text/plain=gone.desktop;code.desktop;
            """)
        let system = AssociationList("[Default Applications]\ntext/plain=editor.desktop\n[Removed Associations]\napplication/json=code.desktop;\n")
        let defaults = DefaultApps(apps: apps, lists: [user, system], types: try types(in: folder))
        // One that isn't installed is passed over.
        #expect(defaults.app(for: "text/plain")?.id == "code")
        #expect(defaults.apps(for: "text/plain").map(\.id) == ["code", "editor"])
        // Without a choice, the one added, then those of what it's a kind of.
        #expect(defaults.app(for: "application/json")?.id == "other")
        #expect(defaults.apps(for: "application/json").map(\.id) == ["other", "editor", "code"])
        #expect(defaults.app(for: "text/x-swift")?.id == "code")
        #expect(defaults.apps(forExactly: "text/x-swift").isEmpty)
        #expect(defaults.apps(forExactly: "text/plain").map(\.id) == ["code", "editor"])
        #expect(defaults.app(opening: URL(string: "HTTP://example.com")!)?.id == "web")
        #expect(defaults.app(for: "image/png") == nil)
        let without = DefaultApps(apps: apps, lists: [system], types: try types(in: folder))
        #expect(without.app(for: "text/plain")?.id == "editor")
    }

    @Test func writesOnlyWhatChanges() throws {
        let folder = ApplicationsTests.Folder()
        let environment = ["HOME": folder.url.path, "XDG_CURRENT_DESKTOP": "Cacao"]
        let file = folder.folder(".config").appendingPathComponent("mimeapps.list")
        func read() throws -> String { try String(contentsOf: file, encoding: .utf8) }

        try DefaultApps.choose(app("web", "text/html;"), for: ["text/html", "x-scheme-handler/http"], environment: environment)
        #expect(try read() == """
            [Default Applications]
            text/html=web.desktop;
            x-scheme-handler/http=web.desktop;

            [Added Associations]
            x-scheme-handler/http=web.desktop;

            """)

        try "# Mine\n[Default Applications]\ntext/html=old.desktop\nimage/png=view.desktop\n\n[Other]\na=b\n".write(to: file, atomically: true, encoding: .utf8)
        try DefaultApps.choose(app("web", "text/html;"), for: ["text/html"], environment: environment)
        #expect(try read() == "# Mine\n[Default Applications]\ntext/html=web.desktop;\nimage/png=view.desktop\n\n[Other]\na=b\n")
        try DefaultApps.choose(nil, for: ["text/html"], environment: environment)
        #expect(try read() == "# Mine\n[Default Applications]\nimage/png=view.desktop\n\n[Other]\na=b\n")

        // The desktop's own file would win, so it's changed too.
        let own = folder.folder(".config").appendingPathComponent("cacao-mimeapps.list")
        try "[Default Applications]\nimage/png=x.desktop\n".write(to: own, atomically: true, encoding: .utf8)
        try DefaultApps.choose(app("view", "image/png;"), for: ["image/png", "image/gif"], environment: environment)
        #expect(try String(contentsOf: own, encoding: .utf8) == "[Default Applications]\nimage/png=view.desktop;\n")
        #expect(AssociationList(try read()).defaults["image/gif"] == ["view"])
    }

    @Test func passesWhatToOpen() {
        let file = URL(fileURLWithPath: "/tmp/a b.txt"), link = URL(string: "https://example.com/x")!
        #expect(app("a", "", exec: "a --new %f %i").commandLine(opening: [file, link]) == ["a", "--new", "/tmp/a b.txt"])
        #expect(app("a", "", exec: "a %F").commandLine(opening: [file, file]) == ["a", "/tmp/a b.txt", "/tmp/a b.txt"])
        #expect(app("a", "", exec: "a %U 100%%").commandLine(opening: [file, link]) == ["a", "file:///tmp/a%20b.txt", "https://example.com/x", "100%"])
        #expect(app("a", "", exec: "a").commandLine(opening: [file]) == ["a", "/tmp/a b.txt"])
        #expect(app("a", "", exec: "a %U").commandLine(opening: []) == ["a"])
    }

    @Test func aKindHasItsTypes() {
        let player = app("player", "audio/mpeg;audio/flac;video/mp4;")
        #expect(DefaultAppKind.music.types(for: player) == ["audio/mpeg", "audio/flac"])
        #expect(DefaultAppKind.web.types(for: player).contains("x-scheme-handler/https"))
        #expect(DefaultAppKind.documents.types(for: player) == ["application/pdf"])
    }
}
