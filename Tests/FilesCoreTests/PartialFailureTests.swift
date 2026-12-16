import Foundation
import Testing
@testable import FilesCore

/// A folder of its own for a test, removed afterwards.
private func withScratchFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("PartialFailureTests-\(UUID().uuidString)", isDirectory: true)
        .resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

private func exists(_ url: URL) -> Bool {
    FileManager.default.fileExists(atPath: url.path)
}

private func text(_ url: URL) throws -> String {
    try String(contentsOf: url, encoding: .utf8)
}

@discardableResult
private func write(_ contents: String, to url: URL) throws -> URL {
    try Data(contents.utf8).write(to: url)
    return url
}

/// Every name in a folder, hidden ones too, in order.
private func names(in folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
}

/// What happens to files when a change can't be finished.
@Suite struct PartialFailureTests {

    // MARK: Renaming

    @Test func aRenamingThatFailsLeavesEveryNameAsItWas() throws {
        try withScratchFolder { folder in
            let first = try write("one", to: folder.appendingPathComponent("a.txt"))
            let gone = folder.appendingPathComponent("gone.txt")
            let last = try write("three", to: folder.appendingPathComponent("c.txt"))
            #expect(throws: (any Error).self) {
                try BatchRename.template("New [1]").apply(to: [first, gone, last])
            }
            #expect(try names(in: folder) == ["a.txt", "c.txt"])
            #expect(try text(first) == "one")
        }
    }

    @Test func itemsOfSeveralFoldersAreRenamedWhereTheyAre() throws {
        try withScratchFolder { folder in
            let one = try FileOperations.createFolder(named: "One", in: folder)
            let two = try FileOperations.createFolder(named: "Two", in: folder)
            let first = try write("1", to: one.appendingPathComponent("a.txt"))
            let second = try write("2", to: two.appendingPathComponent("b.txt"))
            try BatchRename.template("New [1]").apply(to: [first, second])
            #expect(try names(in: one) == ["New 1.txt"])
            #expect(try names(in: two) == ["New 2.txt"])
        }
    }

    @Test func tradedNamesAreTradedBack() throws {
        try withScratchFolder { folder in
            let first = try write("one", to: folder.appendingPathComponent("1.txt"))
            let second = try write("two", to: folder.appendingPathComponent("2.txt"))
            var stack = UndoStack()
            stack.record(.moved(try BatchRename.template("[1]").apply(to: [second, first])))
            #expect(try text(first) == "two")
            try stack.undo()
            #expect(try text(first) == "one")
            #expect(try text(second) == "two")
            try stack.redo()
            #expect(try text(first) == "two")
        }
    }

    @Test func aFolderComesBackFromTheTrash() throws {
        try withScratchFolder { folder in
            let trash = Trash(directory: folder.appendingPathComponent("Trash"))
            let papers = try FileOperations.createFolder(named: "Papers", in: folder)
            try write("text", to: papers.appendingPathComponent("a.txt"))
            var stack = UndoStack()
            stack.record(.trashed([Transfer(source: papers, destination: try trash.trash(papers))], trash))
            #expect(!exists(papers))
            try stack.undo()
            #expect(try names(in: papers) == ["a.txt"])
            try stack.redo()
            #expect(!exists(papers))
            try stack.undo()
            #expect(try names(in: papers) == ["a.txt"])
        }
    }

    // MARK: Copying and moving

    @Test func replacingAnItemWithItselfKeepsIt() throws {
        try withScratchFolder { folder in
            let file = try write("text", to: folder.appendingPathComponent("a.txt"))
            // The same folder, whether or not it's said to be one.
            for isDirectory in [true, false] {
                let same = URL(fileURLWithPath: folder.path, isDirectory: isDirectory)
                try FileOperations.copy([file], to: same, policy: .replace)
                #expect(try text(file) == "text")
            }
            #expect(try names(in: folder) == ["a 2.txt", "a 3.txt", "a.txt"])
        }
    }

    @Test func whatWasMovedBeforeAFailureIsTold() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let file = try write("a", to: folder.appendingPathComponent("a.txt"))
            let gone = folder.appendingPathComponent("gone.txt")
            let moved = Transfer(source: file, destination: target.appendingPathComponent("a.txt"))
            do {
                try FileOperations.move([file, gone], to: target)
                Issue.record("The second item isn't there to move")
            } catch let error as PartialChange {
                #expect(error.change == .moved([moved]))
            }
            do {
                try FileOperations.copy([moved.destination, gone], to: folder)
                Issue.record("The second item isn't there to copy")
            } catch let error as PartialChange {
                #expect(error.change == .created([file]))
            }
            // With nothing done, the failure is only itself.
            #expect(throws: (any Error).self) { try FileOperations.copy([gone], to: target) }
            do { try FileOperations.copy([gone], to: target) } catch { #expect(!(error is PartialChange)) }
        }
    }

    @Test func aCopyThatFailsLeavesNothingBehind() throws {
        try withScratchFolder { folder in
            let source = try FileOperations.createFolder(named: "Source", in: folder)
            try write("a", to: source.appendingPathComponent("a.txt"))
            let secret = try write("b", to: source.appendingPathComponent("b.txt"))
            try FileProperties.setPermissions(Permissions(mode: 0), of: secret)
            // To the superuser, as in a container, nothing is unreadable.
            guard !FileManager.default.isReadableFile(atPath: secret.path) else { return }
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let old = try FileOperations.createFolder(named: "Source", in: target)
            try write("old", to: old.appendingPathComponent("old.txt"))

            #expect(throws: (any Error).self) { try FileOperations.copy([source], to: target) }
            #expect(try names(in: target) == ["Source"])
            // Nor is what was to be replaced lost.
            #expect(throws: (any Error).self) { try FileOperations.copy([source], to: target, policy: .replace) }
            #expect(try names(in: target) == ["Source"])
            #expect(try text(old.appendingPathComponent("old.txt")) == "old")
        }
    }

    @Test func anItemDoesntReplaceTheFolderItsIn() throws {
        try withScratchFolder { folder in
            let outer = try FileOperations.createFolder(named: "Same", in: folder)
            let inner = try FileOperations.createFolder(named: "Same", in: outer)
            try write("x", to: inner.appendingPathComponent("x.txt"))
            #expect(throws: FileOperations.Failure.replacesItsFolder("Same")) {
                try FileOperations.copy([inner], to: folder, policy: .replace)
            }
            #expect(throws: FileOperations.Failure.replacesItsFolder("Same")) {
                try FileOperations.move([inner], to: folder, policy: .replace)
            }
            #expect(try text(inner.appendingPathComponent("x.txt")) == "x")
        }
    }

    @Test func aMoveCanReplace() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let file = try write("new", to: folder.appendingPathComponent("a.txt"))
            let old = try write("old", to: target.appendingPathComponent("a.txt"))
            try FileOperations.move([file], to: target, policy: .replace)
            #expect(try text(old) == "new")
            #expect(!exists(file))
            #expect(try names(in: target) == ["a.txt"])
        }
    }

    @Test func aFolderIsntCopiedIntoItselfThroughALink() throws {
        try withScratchFolder { folder in
            let outer = try FileOperations.createFolder(named: "Outer", in: folder)
            try FileOperations.createFolder(named: "Inner", in: outer)
            let link = folder.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outer)
            #expect(throws: FileOperations.Failure.intoItself("Outer")) {
                try FileOperations.copy([outer], to: link.appendingPathComponent("Inner"))
            }
            // The link itself is only a link, which goes anywhere.
            try FileOperations.copy([link], to: outer)
            #expect(FileOperations.isSymbolicLink(outer.appendingPathComponent("link")))
        }
    }

    // MARK: The trash

    @Test func trashingThatFailsLeavesNoRecord() throws {
        try withScratchFolder { folder in
            let trash = Trash(directory: folder.appendingPathComponent("Trash"))
            #expect(throws: (any Error).self) { try trash.trash(folder.appendingPathComponent("gone.txt")) }
            let records = try names(in: trash.info), files = try names(in: trash.files)
            #expect(records.isEmpty)
            #expect(files.isEmpty)
        }
    }

    @Test func emptyingGoesOnPastWhatCantBeDeleted() throws {
        try withScratchFolder { folder in
            let trash = Trash(directory: folder.appendingPathComponent("Trash"))
            let stuck = try FileOperations.createFolder(named: "A", in: folder)
            let inner = try write("x", to: stuck.appendingPathComponent("x.txt"))
            let file = try write("b", to: folder.appendingPathComponent("b.txt"))
            let trashed = try trash.trash(stuck)
            try trash.trash(file)
            // Nothing can be taken out of a folder that can't be written.
            try FileProperties.setPermissions(Permissions(mode: 0o500), of: trashed)
            defer { try? FileProperties.setPermissions(Permissions(mode: 0o700), of: trashed) }
            guard !FileManager.default.isWritableFile(atPath: trashed.path) else { return }

            #expect(throws: (any Error).self) { try trash.empty() }
            // What's left is still listed, and can still be put back.
            #expect(trash.items().map(\.originalURL.lastPathComponent) == ["A"])
            #expect(exists(trashed.appendingPathComponent(inner.lastPathComponent)))
        }
    }

    @Test func restoringTellsWhatCameBackBeforeAFailure() throws {
        try withScratchFolder { folder in
            let trash = Trash(directory: folder.appendingPathComponent("Trash"))
            let first = try write("a", to: folder.appendingPathComponent("a.txt"))
            let second = try write("b", to: folder.appendingPathComponent("b.txt"))
            try trash.trash(first)
            try trash.trash(second)
            try write("other", to: second)
            do {
                try trash.restore(trash.items())
                Issue.record("The second item's place is taken")
            } catch let error as PartialChange {
                #expect(error.change == .restored([first], trash))
            }
            #expect(try text(second) == "other")
            #expect(trash.items().count == 1)
        }
    }

    // MARK: Undoing

    @Test func anUndoThatStopsPartWayKeepsTheRestToUndo() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let first = try write("a", to: folder.appendingPathComponent("a.txt"))
            let second = try write("b", to: folder.appendingPathComponent("b.txt"))
            var stack = UndoStack()
            stack.record(.moved(try FileOperations.move([first, second], to: target)))
            // Something else takes the first's place.
            try write("other", to: first)
            #expect(throws: FileOperations.Failure.nameTaken("a.txt")) { try stack.undo() }
            #expect(exists(second))
            // With the place free again, the rest goes back.
            try FileManager.default.removeItem(at: first)
            try stack.undo()
            #expect(try text(first) == "a")
            #expect(!stack.canUndo)
            // And all of it can be made again.
            try stack.redo()
            try stack.redo()
            #expect(try names(in: target) == ["a.txt", "b.txt"])
        }
    }

    @Test func anItemThatsGoneDoesntKeepOlderChangesFromBeingUndone() throws {
        try withScratchFolder { folder in
            let file = try write("a", to: folder.appendingPathComponent("a.txt"))
            let renamed = try FileOperations.rename(file, to: "b.txt")
            var stack = UndoStack()
            stack.record(.moved([Transfer(source: file, destination: renamed)]))
            let other = try write("c", to: folder.appendingPathComponent("c.txt"))
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let moved = try FileOperations.move([other], to: target)
            stack.record(.moved(moved))
            try FileManager.default.removeItem(at: moved[0].destination)

            #expect(throws: (any Error).self) { try stack.undo() }
            try stack.undo()
            #expect(exists(file))
        }
    }

    // MARK: Permissions and archives

    @Test func permissionsArentSetThroughLinks() throws {
        try withScratchFolder { folder in
            let outside = try write("x", to: folder.appendingPathComponent("outside.txt"))
            try FileProperties.setPermissions(Permissions(mode: 0o600), of: outside)
            let inner = try FileOperations.createFolder(named: "Inner", in: folder)
            try FileManager.default.createSymbolicLink(at: inner.appendingPathComponent("link"), withDestinationURL: outside)
            try FileManager.default.createSymbolicLink(
                at: inner.appendingPathComponent("broken"), withDestinationURL: folder.appendingPathComponent("gone")
            )
            let file = try write("y", to: inner.appendingPathComponent("y.txt"))
            try FileProperties.setPermissions(Permissions(mode: 0o755), of: inner, recursively: true)
            #expect(try FileProperties.load(outside).permissions?.symbolic == "rw-------")
            #expect(try FileProperties.load(file).permissions?.symbolic == "rw-r--r--")
        }
    }

    #if os(macOS) || os(Linux)
    @Test func itemsOfSeveralFoldersArePacked() throws {
        try #require(Archive.canCompress)
        try withScratchFolder { folder in
            let one = try FileOperations.createFolder(named: "One", in: folder)
            let two = try FileOperations.createFolder(named: "Two", in: folder)
            let first = try write("1", to: one.appendingPathComponent("same.txt"))
            let second = try write("2", to: two.appendingPathComponent("same.txt"))
            let archive = try Archive.compress([first, second, two])
            let unpacked = try Archive.extract(archive)
            #expect(try text(unpacked.appendingPathComponent("One/same.txt")) == "1")
            #expect(try text(unpacked.appendingPathComponent("Two/same.txt")) == "2")
        }
    }
    #endif
}
