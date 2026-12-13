import Foundation
import Testing
@testable import FilesCore

@Suite struct AppBundleTests {

    /// A folder of apps, as `/data/apps` is: a program's bundle, a guest's,
    /// a shortcut to one elsewhere, a folder only named like a bundle, and a
    /// file.
    private func folderOfApps() throws -> (apps: URL, system: URL) {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("AppBundleTests-\(UUID().uuidString)", isDirectory: true)
        let apps = base.appendingPathComponent("apps", isDirectory: true)
        let system = base.appendingPathComponent("system/org.example.files.app", isDirectory: true)

        let program = apps.appendingPathComponent("org.example.calculator.app")
        try files.createDirectory(at: program, withIntermediateDirectories: true)
        try Data(#"{ "formatVersion" : 1, "id" : "org.example.calculator", "name" : "Calculator" }"#.utf8)
            .write(to: program.appendingPathComponent("manifest.json"))

        let guest = apps.appendingPathComponent("org.example.notes.app")
        try files.createDirectory(at: guest, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.notes", "CFBundleName": "Notes", "CFBundleDisplayName": "My Notes"],
            format: .xml, options: 0)
        try plist.write(to: guest.appendingPathComponent("Info.plist"))

        try files.createDirectory(at: system, withIntermediateDirectories: true)
        try Data(#"{ "name" : "Files" }"#.utf8).write(to: system.appendingPathComponent("manifest.json"))
        try files.createSymbolicLink(at: apps.appendingPathComponent("org.example.files.app"), withDestinationURL: system)

        try files.createDirectory(at: apps.appendingPathComponent("Unfinished.app"), withIntermediateDirectories: true)
        try Data("notes".utf8).write(to: apps.appendingPathComponent("readme.txt"))
        return (apps, system)
    }

    @Test func appsAreListedByTheirNames() throws {
        let (apps, _) = try folderOfApps()
        let items = try DirectoryListing.load(apps)
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })

        #expect(byName["org.example.calculator.app"]?.kind == .app)
        #expect(byName["org.example.calculator.app"]?.displayName == "Calculator")
        #expect(byName["org.example.calculator.app"]?.size == nil)
        #expect(byName["org.example.notes.app"]?.displayName == "My Notes")
        // A shortcut to an app is the app.
        #expect(byName["org.example.files.app"]?.kind == .app)
        #expect(byName["org.example.files.app"]?.displayName == "Files")
        // Without a manifest or Info.plist, it's a folder.
        #expect(byName["Unfinished.app"]?.kind == .folder)
        #expect(byName["Unfinished.app"]?.displayName == "Unfinished.app")
        #expect(byName["readme.txt"]?.displayName == "readme.txt")

        // Ordered by the names they're shown by, after the folder.
        #expect(items.map(\.displayName) == ["Unfinished.app", "Calculator", "Files", "My Notes", "readme.txt"])
    }

    @Test func appsAreStartedByTheirFormat() throws {
        let (apps, _) = try folderOfApps()
        let program = try #require(AppBundle(url: apps.appendingPathComponent("org.example.calculator.app")))
        #expect(program.format == .program)
        let command = try program.command(environment: ["PATH": "/nonexistent"])
        #expect(command.program == apps.appendingPathComponent("org.example.calculator.app/run.sh"))
        #expect(command.arguments.isEmpty)

        // A guest runs in linux-app-host, given the bundle's path.
        let guest = try #require(AppBundle(url: apps.appendingPathComponent("org.example.notes.app")))
        #expect(guest.format == .guest)
        #expect(throws: FileOperations.Failure.self) {
            try guest.command(environment: ["PATH": "/nonexistent"])
        }
        let bin = apps.deletingLastPathComponent().appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let runner = bin.appendingPathComponent("linux-app-host")
        try Data("#!/bin/sh\n".utf8).write(to: runner)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runner.path)
        let hosted = try guest.command(environment: ["PATH": bin.path])
        #expect(hosted.program.path == runner.path)
        #expect(hosted.arguments == [guest.url.path])
    }

    @Test func searchFindsAnAppAndNotWhatItHolds() throws {
        let (apps, _) = try folderOfApps()
        let found = FileSearch.find(FileQuery(text: "calc"), in: apps)
        #expect(found.map(\.displayName) == ["Calculator"])
        // By the name it's shown by, too.
        #expect(FileSearch.find(FileQuery(text: "My Notes"), in: apps).map(\.kind) == [.app])
        #expect(FileSearch.find(FileQuery(text: "manifest"), in: apps).isEmpty)
    }
}
