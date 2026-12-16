//
//  ScreenshotCoreTests.swift
//  CoreApps
//

import FilesCore
import Foundation
import ScreenshotCore
import Testing

@Test func requestsBecomeTheToolsArguments() {
    #expect(ScreenshotRequest().arguments == ["--screen"])
    #expect(ScreenshotRequest(mode: .area, copiesToClipboard: true).arguments == ["--area", "--clipboard"])
    #expect(ScreenshotRequest(mode: .window, delay: 5, showsPointer: true).arguments
        == ["--window", "--delay", "5", "--pointer"])
}

@Test func screensWaitForTheAppToClose() {
    #expect(ScreenshotRequest().takenAfterClosing.arguments == ["--screen", "--delay", "1"])
    #expect(ScreenshotRequest(delay: 5).takenAfterClosing.delay == 5)
    #expect(ScreenshotRequest(mode: .area).takenAfterClosing.arguments == ["--area"])
}

@Test func screenshotsAreInPictures() {
    let home = URL(fileURLWithPath: "/home/someone", isDirectory: true)
    #expect(SavedScreenshots.folder(UserFolders(home: home, configuration: "")).path
        == "/home/someone/Pictures/Screenshots")
    let folders = UserFolders(home: home, configuration: "XDG_PICTURES_DIR=\"$HOME/Images\"\n")
    #expect(SavedScreenshots.folder(folders).path == "/home/someone/Images/Screenshots")
}

@Test func listsTheNewestFirst() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    for (index, name) in ["Screenshot 1.png", "Screenshot 2.png", "notes.txt", "Screenshot 3.jpg"].enumerated() {
        let url = folder.appendingPathComponent(name)
        try Data().write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: TimeInterval(1_000 * (index + 1)))],
            ofItemAtPath: url.path
        )
    }
    #expect(SavedScreenshots.list(in: folder).map(\.name) == ["Screenshot 3", "Screenshot 2", "Screenshot 1"])
    #expect(SavedScreenshots.list(in: folder, limit: 1).map(\.name) == ["Screenshot 3"])
    #expect(SavedScreenshots.list(in: folder.appendingPathComponent("none")).isEmpty)
}

@Test func findsTheToolOnThePath() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let tool = folder.appendingPathComponent(ScreenshotTool.program)
    try Data("#!/bin/sh\n".utf8).write(to: tool)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    #expect(ScreenshotTool.locate(environment: ["PATH": folder.path])?.path == tool.path)
}
