//
//  Document.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import FilesCore
import Foundation
import TextCore

/// Why a file isn't opened.
enum DocumentFailure: Error {
    case tooLarge(Int)
    case notText
    case system(String)

    var message: String {
        switch self {
        case let .tooLarge(bytes): "This file is \(ByteCount.format(Int64(bytes))), more than the editor opens."
        case .notText: "This file isn't text."
        case let .system(reason): reason
        }
    }
}

/// A file as it was when last read or written, for telling whether another
/// program changed it since.
private struct FileStamp: Equatable {

    var size: Int?

    var modified: Date?

    /// `nil` where there's no file.
    init?(of url: URL) {
        // Not from the URL, which may remember what it once was told.
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path) else {
            return nil
        }
        size = (attributes[.size] as? NSNumber)?.intValue
        modified = attributes[.modificationDate] as? Date
    }
}

/// The documents with something unsaved, which are saved as the program
/// ends: closing the last window ends it, without the editor's view hearing
/// of it.
@MainActor
private enum Unsaved {

    private static var documents: [ObjectIdentifier: Document] = [:]

    private static var savesAtExit = false

    static func keep(_ document: Document) {
        documents[ObjectIdentifier(document)] = document
        guard !savesAtExit else { return }
        savesAtExit = true
        atexit {
            // The program ends on the main thread, and nowhere else is it
            // safe to look.
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated {
                for document in Array(Unsaved.documents.values) { document.leave() }
            }
        }
    }

    static func forget(_ document: Document) {
        documents[ObjectIdentifier(document)] = nil
    }
}

/// A text file being edited: its text, the edits made to it, and where it
/// is on disk.
///
/// Edits are saved by themselves shortly after typing stops, as a window
/// may close without asking first. Three things wait for the user instead:
/// a file another program changed, one whose bytes can't all be written
/// back, and one that just failed to save.
@MainActor
final class Document: ObservableObject {

    /// The largest file opened. Larger ones wait for a text view that
    /// doesn't keep the whole file as one string.
    static let byteLimit = 5 << 20

    @Published private(set) var url: URL

    /// The text in the editor.
    @Published var text: String {
        didSet {
            // An edit recorded already, as undoing is, only needs saving.
            if text != history.current { history.record(text, at: Self.now) }
            if text != oldValue {
                Unsaved.keep(self)
                saveSoon()
            }
        }
    }

    @Published private(set) var history: EditHistory

    /// The file's encoding and line endings, kept for writing it back.
    @Published private(set) var file: TextFile

    /// What went wrong, shown until dismissed.
    @Published var failure: String?

    /// Whether to ask which to keep: another program changed the file since
    /// it was read.
    @Published var asksWhichToKeep = false

    /// The document as it was opened or last saved by hand, which
    /// discarding the changes goes back to.
    @Published private var kept: TextFile

    /// The line endings the file on disk has.
    @Published private var savedLineEnding: LineEnding

    private var stamp: FileStamp?

    /// Whether saving waits for the user: the last try didn't work, or
    /// they have yet to say which to keep.
    private var waits = false

    /// The save to come, and since when there's been something to save.
    private var saving: Task<Void, Never>?

    private var unsavedSince: Double?

    /// How long after the last edit it's saved, in seconds, and the longest
    /// it waits while typing goes on.
    private static let pause = 1.0, longestWait = 10.0

    private static var now: Double {
        ProcessInfo.processInfo.systemUptime
    }

    init(url: URL) throws {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.byteLimit else { throw DocumentFailure.tooLarge(size) }
        // Before it's read: a change while it is counts as one.
        stamp = FileStamp(of: url)
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw DocumentFailure.system(error.localizedDescription)
        }
        guard let read = try? TextFile(bytes: [UInt8](data)) else { throw DocumentFailure.notText }
        self.url = url
        file = read
        text = read.text
        history = EditHistory(read.text)
        kept = read
        savedLineEnding = read.lineEnding
    }

    var name: String { url.lastPathComponent }

    /// Whether there's something the file on disk doesn't have.
    var isModified: Bool { history.isModified || file.lineEnding != savedLineEnding }

    /// Whether there are changes to discard, saved or not.
    var canDiscard: Bool { text != kept.text || file.lineEnding != kept.lineEnding }

    /// Whether the document is saved without being asked to.
    private var savesItself: Bool { !file.isDamaged && !waits }

    // MARK: Saving

    /// Saves the document as the user asks to, or asks which to keep if
    /// another program changed the file.
    func save() {
        guard !isChangedOnDisk else {
            asksWhichToKeep = true
            return
        }
        saveMine()
    }

    /// Saves the document over whatever the file now holds.
    func saveMine() {
        if write(to: url) { kept = file }
    }

    /// Whether another program changed the file. One it deleted can only
    /// gain from being written again.
    private var isChangedOnDisk: Bool {
        guard let now = FileStamp(of: url) else { return false }
        return now != stamp
    }

    /// Saves the document once typing stops for a moment.
    private func saveSoon() {
        saving?.cancel()
        guard savesItself, isModified else { return }
        let since = unsavedSince ?? Self.now
        unsavedSince = since
        let wait = min(Self.pause, max(0, since + Self.longestWait - Self.now))
        saving = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1e9))
            guard !Task.isCancelled else { return }
            self?.saveByItself()
        }
    }

    private func saveByItself() {
        guard savesItself, isModified else { return }
        if isChangedOnDisk {
            waits = true
            asksWhichToKeep = true
        } else {
            write(to: url)
        }
    }

    /// Saves what's unsaved as the document is left. With nobody to ask, a
    /// document that can't save itself goes into a file beside its own.
    func leave() {
        saving?.cancel()
        Unsaved.forget(self)
        guard isModified else { return }
        if savesItself, !isChangedOnDisk, write(to: url) { return }
        let folder = url.deletingLastPathComponent()
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        _ = write(to: folder.appendingPathComponent(FileName.unique(url.lastPathComponent, among: taken)))
    }

    /// Writes the text to a file, in the document's encoding and with its
    /// line endings.
    ///
    /// - Returns: Whether it could be.
    @discardableResult
    private func write(to url: URL) -> Bool {
        saving?.cancel()
        unsavedSince = nil
        var written = file
        written.text = text
        do {
            // Replacing a link would leave the file it leads to as it was.
            try Data(written.bytes).write(to: url.resolvingSymlinksInPath(), options: .atomic)
        } catch {
            waits = true
            failure = error.localizedDescription
            return false
        }
        // What was written is whole, and a text Latin-1 couldn't hold was
        // written as UTF-8.
        file = TextFile(text: text, encoding: written.canKeepEncoding ? written.encoding : .utf8, lineEnding: written.lineEnding)
        savedLineEnding = file.lineEnding
        waits = false
        stamp = FileStamp(of: url)
        history.markSaved()
        Unsaved.forget(self)
        return true
    }

    /// Writes the text to another file in the same folder, which becomes
    /// the document's.
    func save(as name: String) {
        let destination = url.deletingLastPathComponent().appendingPathComponent(name)
        guard destination.path != url.path else { return save() }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            failure = "There is already a file named “\(name)”."
            return
        }
        guard write(to: destination) else { return }
        url = destination
        kept = file
    }

    // MARK: Editing

    func undo() {
        if let previous = history.undo() { text = previous }
    }

    func redo() {
        if let next = history.redo() { text = next }
    }

    /// Replaces every match of a search.
    ///
    /// - Returns: How many were replaced.
    @discardableResult
    func replaceAll(_ search: TextSearch, with replacement: String) -> Int {
        let result = search.replacingAll(in: text, with: replacement)
        guard result.count > 0 else { return 0 }
        history.record(result.text, at: Self.now, isSeparate: true)
        text = result.text
        return result.count
    }

    func replace(_ match: TextMatch, of search: TextSearch, with replacement: String) {
        let result = search.replacing(match, in: text, with: replacement)
        guard result != text else { return }
        history.record(result, at: Self.now, isSeparate: true)
        text = result
    }

    /// Goes back to the document as it was opened or last saved by hand.
    /// It can be undone, as any edit can.
    func discardChanges() {
        file.lineEnding = kept.lineEnding
        replaceText(with: kept.text)
        saveSoon()
    }

    /// Takes the file as another program left it. The text there was can be
    /// had back by undoing.
    func reload() {
        let stamp = FileStamp(of: url)
        guard let data = try? Data(contentsOf: url), let read = try? TextFile(bytes: [UInt8](data)) else {
            failure = "The file couldn't be read again."
            return
        }
        saving?.cancel()
        unsavedSince = nil
        self.stamp = stamp
        file = read
        kept = read
        savedLineEnding = read.lineEnding
        waits = false
        replaceText(with: read.text)
        saving?.cancel()
        history.markSaved()
        Unsaved.forget(self)
    }

    private func replaceText(with text: String) {
        history.record(text, at: Self.now, isSeparate: true)
        self.text = text
    }

    func setLineEnding(_ ending: LineEnding) {
        file.lineEnding = ending
        Unsaved.keep(self)
        saveSoon()
    }

    /// Makes a new, empty document in a folder.
    static func create(in folder: URL) throws -> URL {
        let taken = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let url = folder.appendingPathComponent(DocumentName.untitled(among: taken))
        try Data().write(to: url, options: .withoutOverwriting)
        return url
    }
}

#endif
