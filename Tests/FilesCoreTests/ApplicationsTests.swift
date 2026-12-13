import Foundation
import Testing
@testable import FilesCore

@Suite struct ApplicationsTests {

    /// A folder for a test, removed after it.
    final class Folder {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ApplicationsTests-\(UUID().uuidString)")

        deinit { try? FileManager.default.removeItem(at: url) }

        func folder(_ path: String) -> URL {
            url.appendingPathComponent(path, isDirectory: true)
        }

        func write(_ name: String, in path: String, contents: String) throws {
            let directory = folder(path)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try contents.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
    }

    static func entry(_ name: String, extra: String = "") -> String {
        "[Desktop Entry]\nType=Application\nName=\(name)\nExec=\(name.lowercased()) %U\n\(extra)"
    }

    let steam = """
        [Desktop Entry]
        Type=Application
        Name=Steam
        Name[es]=Steam (Perú)
        Comment=Application for managing and playing games
        Keywords=Games;Store\\;Library;
        Keywords[es]=Juegos;Tienda;
        Exec="/usr/games/steam" -silent %U
        TryExec=/nonexistent/steam
        OnlyShowIn=Cacao;GNOME;
        NotShowIn=KDE;

        [Desktop Action Store]
        Name=Store
        Exec=steam steam://store
        """

    @Test func readsAnEntry() throws {
        let file = URL(fileURLWithPath: "/usr/share/applications/steam.desktop")
        let app = try #require(Application(id: "steam", contents: steam, file: file, languages: []))
        #expect(app.name == "Steam")
        #expect(app.keywords == ["Games", "Store;Library"])
        #expect(app.commandLine == ["/usr/games/steam", "-silent"])
        #expect(app.onlyShowIn == ["Cacao", "GNOME"])
        #expect(app.tryExec == "/nonexistent/steam")
        // The action's group doesn't count as the main one.
        #expect(app.exec == "\"/usr/games/steam\" -silent %U")

        let spanish = try #require(Application(id: "steam", contents: steam, file: file, languages: ["es_PE", "es"]))
        #expect(spanish.name == "Steam (Perú)")
        #expect(spanish.untranslatedName == "Steam")
        #expect(spanish.keywords == ["Juegos", "Tienda"])
        #expect(Application(id: "link", contents: "[Desktop Entry]\nType=Link\nName=Home\n", file: file) == nil)
    }

    @Test func languagesFromTheLocale() {
        #expect(Applications.languages(environment: ["LANG": "es_PE.UTF-8@euro"]) == ["es_PE@euro", "es_PE", "es@euro", "es"])
        #expect(Applications.languages(environment: ["LANG": "C.UTF-8"]).isEmpty)
    }

    @Test func showsWhatTheEntrySays() throws {
        let app = try #require(Application(id: "steam", contents: steam, file: URL(fileURLWithPath: "/a"), languages: []))
        let installed: (String) -> Bool = { _ in true }
        #expect(app.isShown(desktops: ["cacao"], isInstalled: installed))
        #expect(!app.isShown(desktops: ["XFCE"], isInstalled: installed))
        #expect(!app.isShown(desktops: ["GNOME", "KDE"], isInstalled: installed))
        #expect(!app.isShown(desktops: ["Cacao"]), "its TryExec isn't installed")
        #expect(Applications.currentDesktops(environment: [:]) == ["Cacao"])
    }

    @Test func searchFindsEveryWord() throws {
        let app = try #require(Application(id: "steam", contents: steam, file: URL(fileURLWithPath: "/a"), languages: ["es"]))
        #expect(app.matches(search: ""))
        #expect(app.matches(search: "peru tienda"))
        #expect(app.matches(search: "STEAM"))
        #expect(!app.matches(search: "steam editor"))
    }

    @Test func readsTheFoldersInOrder() throws {
        let folder = Folder()
        try folder.write("a.desktop", in: "home/applications", contents: Self.entry("Zebra"))
        try folder.write("a.desktop", in: "usr/applications", contents: Self.entry("Shadowed"))
        try folder.write("b.desktop", in: "usr/applications", contents: Self.entry("Apple"))
        try folder.write("c.desktop", in: "usr/applications", contents: Self.entry("Removed"))
        try folder.write("c.desktop", in: "home/applications", contents: Self.entry("Removed", extra: "Hidden=true"))
        try folder.write("d.desktop", in: "usr/applications/vendor", contents: Self.entry("Vendor"))
        try folder.write("org.example.Flat.desktop", in: "flatpak/exports/share/applications", contents: Self.entry("Flat"))
        try folder.write("org.example.Guest.desktop", in: "linux-app/.exports/share/applications", contents: Self.entry("Guest"))
        let apps = Applications.installed(in: [
            folder.folder("home/applications"),
            folder.folder("flatpak/exports/share/applications"),
            folder.folder("linux-app/.exports/share/applications"),
            folder.folder("usr/applications"),
        ], languages: [])
        #expect(apps.map(\.name) == ["Apple", "Flat", "Guest", "Vendor", "Zebra"])
        #expect(apps.map(\.id) == ["b", "org.example.Flat", "org.example.Guest", "vendor-d", "a"])
        #expect(apps.map(\.source) == [.system, .flatpak, .appRuntime, .system, .user])
        #expect(apps.last?.isRemovable == true)
        #expect(apps.first?.isRemovable == false)
        #expect(apps.last?.file.lastPathComponent == "a.desktop")
    }

    @Test func folderFromTheEnvironment() {
        let folders = Applications.folders(environment: ["HOME": "/home/user", "XDG_DATA_DIRS": "/usr/share:/var/lib/flatpak/exports/share"])
        #expect(folders.map(\.path) == [
            "/home/user/.local/share/applications",
            "/usr/share/applications",
            "/var/lib/flatpak/exports/share/applications",
        ])
    }

    @Test func aTerminalAppRunsInTheFirstTerminal() {
        let htop = Application(id: "htop", name: "htop", exec: "htop", terminal: true, file: URL(fileURLWithPath: "/a"))
        #expect(Applications.commandLine(for: htop) { ["foot", "xterm"].contains($0) } == ["foot", "htop"])
        #expect(Applications.commandLine(for: htop) { $0 == "gnome-terminal" } == ["gnome-terminal", "--", "htop"])
        #expect(Applications.commandLine(for: htop) { _ in false } == nil)
        let calculator = Application(id: "calc", name: "Calculator", exec: "calculator %F", file: URL(fileURLWithPath: "/a"))
        #expect(Applications.commandLine(for: calculator) { _ in false } == ["calculator"])
    }

    @Test func iconsFromTheTheme() {
        let data = [URL(fileURLWithPath: "/home/user/.local/share"), URL(fileURLWithPath: "/usr/share")]
        let files: Set<String> = [
            "/usr/share/icons/hicolor/48x48/apps/calc.png",
            "/usr/share/icons/hicolor/256x256/apps/calc.png",
            "/usr/share/icons/Adwaita/256x256/apps/files.png",
            "/usr/share/pixmaps/old.png",
            "/usr/share/icons/hicolor/scalable/apps/vector.svg",
            "/usr/share/icons/hicolor/scalable/apps/calc.svg",
            "/opt/app/icon.png",
        ]
        func icon(_ name: String?, _ size: Int = 64) -> String? {
            Applications.iconFile(named: name, size: size, dataFolders: data, fileExists: files.contains)?.path
        }
        #expect(icon("calc") == "/usr/share/icons/hicolor/48x48/apps/calc.png", "the nearest size")
        #expect(icon("calc", 200) == "/usr/share/icons/hicolor/256x256/apps/calc.png")
        #expect(icon("files") == "/usr/share/icons/Adwaita/256x256/apps/files.png", "the theme before hicolor")
        #expect(icon("old") == "/usr/share/pixmaps/old.png")
        #expect(icon("vector") == "/usr/share/icons/hicolor/scalable/apps/vector.svg", "an SVG when there's no PNG")
        #expect(icon("/opt/app/icon.png") == "/opt/app/icon.png")
        #expect(icon("/opt/app/icon.svg") == nil, "not there")
        #expect(icon("missing") == nil)
        #expect(icon(nil) == nil)
    }

    #if os(Linux)

    /// Waits for a count of changes, for up to five seconds.
    private func wait(for count: Int, in changes: Counter) async -> Bool {
        for _ in 0..<100 {
            if changes.value >= count { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return changes.value >= count
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func add() { lock.withLock { count += 1 } }
    }

    @Test func watcherSeesChangesAndAFolderMadeLater() async throws {
        let folder = Folder()
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let changes = Counter()
        let watcher = FolderWatcher(folders: [folder.folder("flatpak/exports/share/applications")], delay: 0.05) {
            changes.add()
        }
        try folder.write("a.desktop", in: "flatpak/exports/share/applications", contents: Self.entry("A"))
        #expect(await wait(for: 1, in: changes))
        try folder.write("b.desktop", in: "flatpak/exports/share/applications", contents: Self.entry("B"))
        #expect(await wait(for: 2, in: changes))
        withExtendedLifetime(watcher) { }
    }

    @Test func watcherFollowsALink() async throws {
        // As /var/lib/linux-app, a link to /data/apps.
        let folder = Folder()
        let apps = folder.folder("data/apps")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        let link = folder.folder("var/linux-app")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: apps)
        let changes = Counter()
        let watcher = FolderWatcher(folders: [link.appendingPathComponent(".exports/share/applications")], delay: 0.05) {
            changes.add()
        }
        try folder.write("guest.desktop", in: "data/apps/.exports/share/applications", contents: Self.entry("Guest"))
        #expect(await wait(for: 1, in: changes))
        withExtendedLifetime(watcher) { }
    }

    #endif
}
