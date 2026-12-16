import Foundation
import Testing
@testable import FilesCore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// A folder of its own for a test, removed afterwards.
private func withScratchFolder(in parent: URL = FileManager.default.temporaryDirectory, _ body: (URL) throws -> Void) throws {
    let folder = parent
        .appendingPathComponent("BackgroundChangeTests-\(UUID().uuidString)", isDirectory: true)
        .resolvingSymlinksInPath()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { TreeCopy.discard(folder) }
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

/// Progress that asks to stop once something is so.
private func stopping(when isTime: @escaping @Sendable (FileProgress.State) -> Bool) -> FileProgress {
    FileProgress { if isTime($0.state) { $0.cancel() } }
}

/// Changes that run away from the window: how far they've got, stopping
/// them, and what's asked before they start.
@Suite struct BackgroundChangeTests {

    // MARK: Progress

    @Test func aCopyTellsHowFarItHasGot() throws {
        try withScratchFolder { folder in
            let source = try FileOperations.createFolder(named: "Source", in: folder)
            try write(String(repeating: "a", count: 3000), to: source.appendingPathComponent("a.txt"))
            let inner = try FileOperations.createFolder(named: "Inner", in: source)
            try write(String(repeating: "b", count: 1000), to: inner.appendingPathComponent("b.txt"))
            let file = try write("12345", to: folder.appendingPathComponent("c.txt"))
            let target = try FileOperations.createFolder(named: "Target", in: folder)

            let progress = FileProgress()
            #expect(progress.state.fraction == nil)
            try FileOperations.copy([source, file], to: target, progress: progress)
            #expect(progress.state.totalBytes == 4005)
            #expect(progress.state.bytes == 4005)
            #expect(progress.state.items == 2)
            #expect(progress.state.totalItems == 2)
            #expect(progress.state.name == "c.txt")
            #expect(progress.state.fraction == 1)
            #expect(try text(target.appendingPathComponent("Source/Inner/b.txt")).count == 1000)
        }
    }

    @Test func aMoveWithinADiskCopiesNothing() throws {
        try withScratchFolder { folder in
            let file = try write("12345", to: folder.appendingPathComponent("a.txt"))
            let other = try write("12345", to: folder.appendingPathComponent("b.txt"))
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let progress = FileProgress()
            try FileOperations.move([file, other], to: target, progress: progress)
            #expect(progress.state.totalBytes == 0)
            #expect(progress.state.fraction == 1)
        }
    }

    // MARK: Stopping

    @Test func aStoppedCopyKeepsWhatWasFinished() throws {
        try withScratchFolder { folder in
            let files = try (1...4).map { try write("text \($0)", to: folder.appendingPathComponent("\($0).txt")) }
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let progress = stopping { $0.items == 2 }
            var stack = UndoStack()
            do {
                try FileOperations.copy(files, to: target, progress: progress)
                Issue.record("It was asked to stop")
            } catch let partial as PartialChange {
                #expect(partial.reason is CancellationError)
                stack.record(partial.change)
            }
            #expect(try names(in: target) == ["1.txt", "2.txt"])
            #expect(stack.canUndo)
        }
    }

    @Test func aFolderStoppedPartWayLeavesNothing() throws {
        try withScratchFolder { folder in
            let source = try FileOperations.createFolder(named: "Source", in: folder)
            // Not to be written in, as the copy of it then isn't either.
            let locked = try FileOperations.createFolder(named: "Locked", in: source)
            try write("a", to: locked.appendingPathComponent("a.txt"))
            try FileProperties.setPermissions(Permissions(mode: 0o500), of: locked)
            for number in 1...4 {
                try write("text", to: try FileOperations.createFolder(named: "\(number)", in: source).appendingPathComponent("b.txt"))
            }
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            // Wherever it has got to.
            for limit: Int64 in [1, 5, 9, 13] {
                let progress = stopping { $0.bytes >= limit }
                #expect(throws: CancellationError.self) { try FileOperations.copy([source], to: target, progress: progress) }
                let left = try names(in: target)
                #expect(left.isEmpty)
            }
            #expect(try names(in: source) == ["1", "2", "3", "4", "Locked"])
        }
    }

    @Test func stoppedBeforeItStartsNothingIsDone() throws {
        try withScratchFolder { folder in
            let file = try write("a", to: folder.appendingPathComponent("a.txt"))
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let progress = FileProgress()
            progress.cancel()
            #expect(throws: CancellationError.self) { try FileOperations.move([file], to: target, progress: progress) }
            #expect(throws: CancellationError.self) { try FileOperations.duplicate([file], progress: progress) }
            #expect(throws: CancellationError.self) { try FileOperations.deletePermanently([file], progress: progress) }
            #expect(try names(in: folder) == ["Target", "a.txt"])
        }
    }

    @Test func emptyingTheTrashCanBeStopped() throws {
        try withScratchFolder { folder in
            let trash = Trash(directory: folder.appendingPathComponent("Trash"))
            for number in 1...3 { try trash.trash(write("a", to: folder.appendingPathComponent("\(number).txt"))) }
            #expect(throws: CancellationError.self) { try trash.empty(progress: stopping { $0.items == 1 }) }
            // What's left can still be put back.
            #expect(trash.items().count == 2)
            #expect(try names(in: trash.info).count == 2)
        }
    }

    #if os(macOS) || os(Linux)
    @Test func aProgramIsStopped() throws {
        let progress = FileProgress()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { progress.cancel() }
        let start = Date()
        let sleep = try #require(FileOpener.find("sleep"))
        #expect(throws: CancellationError.self) {
            try FileOpener.run(sleep, ["30"], waits: true, progress: progress)
        }
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func aFailedArchiveLeavesNothing() throws {
        try #require(Archive.canCompress)
        try withScratchFolder { folder in
            let bad = try write("not an archive", to: folder.appendingPathComponent("bad.tar.gz"))
            #expect(throws: (any Error).self) { try Archive.extract(bad) }
            #expect(throws: (any Error).self) { try Archive.compress([folder.appendingPathComponent("gone.txt")]) }
            #expect(try names(in: folder) == ["bad.tar.gz"])
        }
    }
    #endif

    // MARK: Names that are taken

    @Test func onlyNamesTakenElsewhereAreAskedAbout() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let taken = try write("new", to: folder.appendingPathComponent("a.txt"))
            try write("old", to: target.appendingPathComponent("a.txt"))
            let free = try write("b", to: folder.appendingPathComponent("b.txt"))
            let inside = try write("c", to: target.appendingPathComponent("c.txt"))
            #expect(FileOperations.conflicts(of: [taken, free, inside], in: target) == [taken])
            // A link that leads nowhere has its name too.
            try FileManager.default.createSymbolicLink(
                at: target.appendingPathComponent("b.txt"), withDestinationURL: folder.appendingPathComponent("gone")
            )
            #expect(FileOperations.conflicts(of: [free], in: target) == [free])
        }
    }

    @Test func eachItemIsAnsweredAbout() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let files = try ["a", "b", "c", "d"].map { try write("new", to: folder.appendingPathComponent("\($0).txt")) }
            for name in ["a", "b", "c"] { try write("old", to: target.appendingPathComponent("\(name).txt")) }

            var pending = PendingTransfer(files, to: target, isMove: true)
            #expect(pending.conflicts == Array(files.prefix(3)))
            pending.answer(.replace)
            pending.answer(.keepBoth)
            #expect(pending.conflicts == [files[2]])
            pending.answer(.skip)
            #expect(pending.conflicts.isEmpty)

            let change = try pending.run()
            #expect(try names(in: target) == ["a.txt", "b 2.txt", "b.txt", "c.txt", "d.txt"])
            #expect(try text(target.appendingPathComponent("a.txt")) == "new")
            #expect(try text(target.appendingPathComponent("b.txt")) == "old")
            #expect(try text(target.appendingPathComponent("c.txt")) == "old")
            // The one skipped stays where it was.
            #expect(try names(in: folder) == ["Target", "c.txt"])
            guard case let .moved(transfers) = change else { return #expect(Bool(false)) }
            #expect(transfers.map(\.source) == [files[0], files[1], files[3]])
        }
    }

    @Test func anAnswerCanBeForAll() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let files = try ["a", "b", "c"].map { try write("new", to: folder.appendingPathComponent("\($0).txt")) }
            for name in ["a", "b", "c"] { try write("old", to: target.appendingPathComponent("\(name).txt")) }
            var pending = PendingTransfer(files, to: target, isMove: false)
            pending.answer(.skip)
            pending.answer(.replace, forAll: true)
            #expect(pending.conflicts.isEmpty)
            let progress = FileProgress()
            _ = try pending.run(progress: progress)
            // What's skipped isn't waited for.
            #expect(progress.state.totalBytes == 6)
            #expect(try ["a", "b", "c"].map { try text(target.appendingPathComponent("\($0).txt")) } == ["old", "new", "new"])
        }
    }

    @Test func itemsWithOneNameDontReplaceEachOther() throws {
        try withScratchFolder { folder in
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            try write("old", to: target.appendingPathComponent("a.txt"))
            let files = try ["One", "Two"].map {
                try write($0, to: try FileOperations.createFolder(named: $0, in: folder).appendingPathComponent("a.txt"))
            }
            var pending = PendingTransfer(files, to: target, isMove: true)
            pending.answer(.replace, forAll: true)
            _ = try pending.run()
            #expect(try names(in: target) == ["a 2.txt", "a.txt"])
            #expect(try text(target.appendingPathComponent("a.txt")) == "One")
            #expect(try text(target.appendingPathComponent("a 2.txt")) == "Two")
        }
    }

    // MARK: What a copy keeps

    @Test func aCopyIsLikeTheOriginal() throws {
        try withScratchFolder { folder in
            let source = try FileOperations.createFolder(named: "Source", in: folder)
            let script = try write("#!/bin/sh", to: source.appendingPathComponent("run.sh"))
            try FileProperties.setPermissions(Permissions(mode: 0o750), of: script)
            try write("", to: source.appendingPathComponent(".empty"))
            let locked = try FileOperations.createFolder(named: "Locked", in: source)
            try write("x", to: locked.appendingPathComponent("x.txt"))
            for (name, path) in [("link", "run.sh"), ("broken", "gone")] {
                try FileManager.default.createSymbolicLink(atPath: source.appendingPathComponent(name).path, withDestinationPath: path)
            }
            let date = Date(timeIntervalSince1970: 1_000_000_000)
            for url in [script, locked] { try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
            try FileProperties.setPermissions(Permissions(mode: 0o500), of: locked)

            let target = try FileOperations.createFolder(named: "Target", in: folder)
            let copy = try #require(try FileOperations.copy([source], to: target).first).destination
            #expect(try names(in: copy) == [".empty", "Locked", "broken", "link", "run.sh"])
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: copy.appendingPathComponent("link").path) == "run.sh")
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: copy.appendingPathComponent("broken").path) == "gone")
            for (name, mode) in [("run.sh", 0o750), ("Locked", 0o500)] {
                let attributes = try FileManager.default.attributesOfItem(atPath: copy.appendingPathComponent(name).path)
                #expect(attributes[.posixPermissions] as? Int == mode)
                #expect(attributes[.modificationDate] as? Date == date)
            }
        }
    }

    @Test func aLargeFileIsCopiedWhole() throws {
        try withScratchFolder { folder in
            var contents = Data((0..<(1 << 16)).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) })
            for _ in 0..<6 { contents.append(contents) }
            contents.append(Data([1, 2, 3]))
            let file = folder.appendingPathComponent("large")
            try contents.write(to: file)
            let copy = try #require(try FileOperations.duplicate([file]).first).destination
            #expect(try Data(contentsOf: copy) == contents)
        }
    }

    @Test func aPipeIsntWaitedFor() throws {
        try withScratchFolder { folder in
            let pipe = folder.appendingPathComponent("pipe")
            try #require(mkfifo(pipe.path, 0o600) == 0)
            #expect(throws: TreeCopy.Problem.self) { try FileOperations.duplicate([pipe]) }
            #expect(try names(in: folder) == ["pipe"])
        }
    }

    #if os(Linux)
    /// A name is any bytes on Linux, and moving a folder to another disk
    /// deletes the original.
    @Test func namesThatArentTextAreCopied() throws {
        try withScratchFolder { folder in
            let source = try FileOperations.createFolder(named: "Source", in: folder)
            func path(_ folder: URL) -> [CChar] { folder.path.utf8CString.dropLast() + [47, -1, -2, 0] }
            let file = open(path(source), O_WRONLY | O_CREAT, 0o600)
            try #require(file >= 0)
            try #require(write(file, "text", 4) == 4)
            close(file)
            let copy = try #require(try FileOperations.duplicate([source]).first).destination
            var status = stat()
            #expect(stat(path(copy), &status) == 0)
            #expect(status.st_size == 4)
        }
    }

    /// Where the system keeps files in memory is a disk of its own.
    @Test func aMoveToAnotherDiskIsACopyThenADeletion() throws {
        let memory = URL(fileURLWithPath: "/dev/shm", isDirectory: true)
        try withScratchFolder { folder in
            guard FileManager.default.isWritableFile(atPath: memory.path), TreeCopy.isElsewhere(folder, than: memory) else { return }
            try withScratchFolder(in: memory) { target in
                let source = try FileOperations.createFolder(named: "Source", in: folder)
                for name in ["a", "b"] {
                    try Data(count: 3 << 20).write(to: source.appendingPathComponent(name))
                }
                // Stopped inside a file, the original is as it was.
                #expect(throws: CancellationError.self) {
                    try FileOperations.move([source], to: target, progress: stopping { $0.bytes > 4 << 20 })
                }
                #expect(try names(in: target).isEmpty)
                #expect(try names(in: source) == ["a", "b"])

                let progress = FileProgress()
                var stack = UndoStack()
                stack.record(.moved(try FileOperations.move([source], to: target, progress: progress)))
                #expect(progress.state.bytes == 6 << 20)
                #expect(progress.state.totalBytes == 6 << 20)
                #expect(!exists(source))
                #expect(try names(in: target.appendingPathComponent("Source")) == ["a", "b"])
                // So does going back, which can be stopped too.
                let begun = stack.beginUndo()
                let reversal = try #require(begun)
                stack.finish(reversal, reversal.run(progress: stopping { $0.bytes > 4 << 20 }))
                #expect(!exists(source))
                #expect(stack.canUndo)
                try stack.undo()
                #expect(try names(in: source) == ["a", "b"])
                #expect(try names(in: target).isEmpty)
            }
        }
    }
    #endif

    // MARK: Undoing

    @Test func aStoppedUndoLeavesTheRestToUndo() throws {
        try withScratchFolder { folder in
            let files = try (1...3).map { try write("\($0)", to: folder.appendingPathComponent("\($0).txt")) }
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            var stack = UndoStack()
            stack.record(.moved(try FileOperations.move(files, to: target)))
            let begun = stack.beginUndo()
            let reversal = try #require(begun)
            #expect(!stack.canUndo)
            let outcome = reversal.run(progress: stopping { $0.items == 1 })
            #expect(outcome.problem is CancellationError)
            stack.finish(reversal, outcome)
            #expect(try names(in: target) == ["1.txt", "2.txt"])
            #expect(stack.canRedo)
            try stack.undo()
            #expect(try names(in: folder) == ["1.txt", "2.txt", "3.txt", "Target"])
        }
    }

    @Test func aChangeMadeDuringAnUndoIsKept() throws {
        try withScratchFolder { folder in
            let file = try write("a", to: folder.appendingPathComponent("a.txt"))
            let target = try FileOperations.createFolder(named: "Target", in: folder)
            var stack = UndoStack()
            stack.record(.moved(try FileOperations.move([file], to: target)))
            let begun = stack.beginUndo()
            let reversal = try #require(begun)
            let outcome = reversal.run()
            let created = try FileOperations.createFolder(named: "New", in: folder)
            stack.record(.created([created]))
            stack.finish(reversal, outcome)
            #expect(stack.done == [.created([created])])
            // As after any change, what was taken back isn't made again.
            #expect(!stack.canRedo)
            #expect(exists(file))
        }
    }

    // MARK: Threads

    /// More at once than there are processors, each waiting for the others.
    @Test func workRunsOnAThreadOfItsOwn() async throws {
        let count = 100
        let started = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<count {
                group.addTask {
                    try await BackgroundWork.run {
                        started.signal()
                        return go.wait(timeout: .now() + 60) == .success
                    }
                }
            }
            group.addTask {
                try await BackgroundWork.run {
                    for _ in 0..<count where started.wait(timeout: .now() + 60) != .success { return false }
                    for _ in 0..<count { go.signal() }
                    return true
                }
            }
            for try await isDone in group { #expect(isDone) }
        }
        await #expect(throws: FileOperations.Failure.missing("a")) {
            try await BackgroundWork.run { throw FileOperations.Failure.missing("a") }
        }
    }
}
