//
//  FilesModel.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation

/// Somewhere the file manager shows: a folder, or a list that isn't one.
enum Place: Hashable {
    case folder(URL)
    case trash
    case starred

    /// Every installed app, from the desktop entries.
    case applications

    /// A disk that isn't mounted, by its identity: a row of the sidebar
    /// with nothing to show yet.
    case disk(String)
}

/// The items cut or copied, waiting to be pasted.
struct Clipboard: Equatable {

    var items: [URL]

    /// Whether pasting moves the items rather than copying them.
    var isCut: Bool
}

/// What every folder the file manager shows has in common: how folders are
/// listed, what's on the clipboard, and the changes that can be undone.
@MainActor
final class FilesModel: ObservableObject {

    @Published var options: ListingOptions { didSet { keep() } }

    /// Whether folders show as a grid of icons rather than a list.
    @Published var showsGrid: Bool { didSet { keep() } }

    @Published var clipboard: Clipboard?

    /// What's to be pasted where some names are taken, while that's asked
    /// about.
    @Published var pending: PendingTransfer?

    @Published var undoStack = UndoStack()

    /// Whether a change is being undone or redone. Another waits for it, as
    /// they go in order.
    @Published private(set) var isReverting = false

    /// What went wrong with the last change, shown until dismissed.
    @Published var failure: String?

    /// Counts the changes made, so listings are read again.
    @Published var changes = 0

    /// The changes being made in the background.
    let jobs = FileJobs()

    let bookmarks = Bookmarks.user()

    let starred = Starred.user()

    let folders = UserFolders()

    /// How folders are shown, kept between runs.
    private struct Settings: Codable {
        var options: ListingOptions
        var showsGrid: Bool
    }

    init() {
        let settings = KeptFile.settings(Settings.self, of: "files")
        options = settings?.options ?? ListingOptions()
        showsGrid = settings?.showsGrid ?? false
    }

    private func keep() {
        KeptFile.keep(Settings(options: options, showsGrid: showsGrid), of: "files")
    }

    /// Reads the listings again as a folder is changed by others, for as
    /// long as the task runs.
    func follow(_ folder: URL) async {
        let (changed, changes) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let watcher = FolderWatcher(folders: [folder], isDeep: false) { changes.yield() }
        for await _ in changed { self.changes += 1 }
        withExtendedLifetime(watcher) { }
    }

    /// Whether the installed apps are listed: desktop entries are Linux's.
    var showsApplications: Bool {
        #if os(Linux)
        true
        #else
        false
        #endif
    }

    /// Whether the trash can be looked into: the system's on macOS can't.
    var showsTrash: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    /// Makes a change that takes no time, remembering it for undoing and
    /// showing why if it can't be made.
    func perform(_ body: () throws -> FileChange?) {
        finish(Result(catching: body))
    }

    /// Makes a change that may take long, in the background. It's shown
    /// with a button to stop it, and goes on if the window is closed.
    ///
    /// - Parameter done: Called after it with whether all of it was made.
    private func start(
        _ title: String, done: ((Bool) -> Void)? = nil, _ body: @escaping @Sendable (FileProgress) throws -> FileChange?
    ) {
        Task {
            do {
                finish(.success(try await jobs.run(title, body)))
                done?(true)
            } catch {
                finish(.failure(error))
                done?(false)
            }
        }
    }

    /// Remembers what came of a change. One that stopped part way is
    /// remembered as far as it got.
    private func finish(_ result: Result<FileChange?, any Error>) {
        switch result {
        case let .success(change):
            if let change { record(change) }
        case let .failure(error):
            if let partial = error as? PartialChange {
                record(partial.change)
                show(partial.reason)
            } else {
                show(error)
            }
        }
        changes += 1
    }

    private func record(_ change: FileChange) {
        undoStack.record(change)
        follow(change)
    }

    /// Shows why a change wasn't made, after any reason shown already.
    private func show(_ error: any Error) {
        // Whoever stopped it knows.
        guard !(error is CancellationError) else { return }
        failure = [failure, error.localizedDescription].compactMap { $0 }.joined(separator: "\n")
    }

    /// What some items are called in what's being done with them.
    private static func describe(_ items: [URL]) -> String {
        items.count == 1 ? "“\(items[0].lastPathComponent)”" : "\(items.count) items"
    }

    /// Makes a change that can't be undone.
    func attempt(_ body: () throws -> Void) {
        perform {
            try body()
            return nil
        }
    }

    /// Keeps stars on items that moved.
    private func follow(_ change: FileChange) {
        if case let .moved(transfers) = change {
            for transfer in transfers {
                try? starred.moved(from: transfer.source, to: transfer.destination)
            }
        }
    }

    /// What undoing would take back, when it can.
    var undoName: String? { isReverting ? nil : undoStack.undoName }

    var redoName: String? { isReverting ? nil : undoStack.redoName }

    func undo() {
        guard let name = undoName, let reversal = undoStack.beginUndo() else { return }
        revert(reversal, "Undoing \(name)")
    }

    func redo() {
        guard let name = redoName, let reversal = undoStack.beginRedo() else { return }
        revert(reversal, "Redoing \(name)")
    }

    private func revert(_ reversal: UndoStack.Reversal, _ title: String) {
        isReverting = true
        Task {
            if let outcome = try? await jobs.run(title, { reversal.run(progress: $0) }) {
                undoStack.finish(reversal, outcome)
                if let reverted = outcome.reverted { follow(reverted) }
                if let problem = outcome.problem { show(problem) }
            }
            isReverting = false
            changes += 1
        }
    }

    // MARK: Changes

    func createFolder(named name: String, in folder: URL) {
        perform { .created([try FileOperations.createFolder(named: name, in: folder)]) }
    }

    func createFile(named name: String, in folder: URL, from template: URL? = nil) {
        perform { .created([try FileOperations.createFile(named: name, in: folder, from: template)]) }
    }

    func rename(_ item: URL, to name: String) {
        perform {
            let renamed = try FileOperations.rename(item, to: name)
            return .moved(renamed == item ? [] : [Transfer(source: item, destination: renamed)])
        }
    }

    func rename(_ items: [URL], with rule: BatchRename) {
        perform { .moved(try rule.apply(to: items)) }
    }

    func trash(_ items: [URL]) {
        start("Moving \(Self.describe(items)) to the Trash") { try FileOperations.moveToTrash(items, progress: $0) }
    }

    func deletePermanently(_ items: [URL]) {
        start("Deleting \(Self.describe(items))") {
            try FileOperations.deletePermanently(items, progress: $0)
            return nil
        }
    }

    /// Puts trashed items back where they were.
    func restore(_ items: [Trash.Item], from trash: Trash) {
        start("Restoring \(Self.describe(items.map(\.originalURL)))") {
            .restored(try trash.restore(items, progress: $0), trash)
        }
    }

    /// Deletes a trashed item for good.
    func delete(_ item: Trash.Item, from trash: Trash) {
        start("Deleting \(Self.describe([item.originalURL]))") { _ in
            try trash.delete(item)
            return nil
        }
    }

    func empty(_ trash: Trash) {
        start("Emptying the Trash") {
            try trash.empty(progress: $0)
            return nil
        }
    }

    func duplicate(_ items: [URL]) {
        start("Duplicating \(Self.describe(items))") {
            .created(try FileOperations.duplicate(items, progress: $0).map(\.destination))
        }
    }

    func link(_ items: [URL], in folder: URL) {
        perform { .created(try FileOperations.links(to: items, in: folder)) }
    }

    func compress(_ items: [URL]) {
        start("Compressing \(Self.describe(items))") { .created([try Archive.compress(items, progress: $0)]) }
    }

    func extract(_ archive: URL) {
        start("Extracting \(Self.describe([archive]))") { .created([try Archive.extract(archive, progress: $0)]) }
    }

    func copy(_ items: [URL]) {
        clipboard = Clipboard(items: items, isCut: false)
    }

    func cut(_ items: [URL]) {
        clipboard = Clipboard(items: items, isCut: true)
    }

    /// Puts what's on the clipboard into a folder, asking first about items
    /// whose names are taken there.
    func paste(into folder: URL) {
        guard let clipboard, pending == nil else { return }
        let transfer = PendingTransfer(clipboard.items, to: folder, isMove: clipboard.isCut)
        if transfer.conflicts.isEmpty { start(transfer) } else { pending = transfer }
    }

    /// Takes the answer about the item being asked about, or about all that
    /// are left, and starts once there are none.
    func answer(_ policy: ConflictPolicy, about item: URL, forAll: Bool) {
        guard var transfer = pending, transfer.conflicts.first == item else { return }
        transfer.answer(policy, forAll: forAll)
        if transfer.conflicts.isEmpty {
            pending = nil
            start(transfer)
        } else {
            pending = transfer
        }
    }

    /// Items that were cut leave the clipboard as they're moved; any that
    /// couldn't be come back to it, unless something else was put there.
    private func start(_ transfer: PendingTransfer) {
        if transfer.isMove { clipboard = nil }
        start("\(transfer.isMove ? "Moving" : "Copying") \(Self.describe(transfer.items))", done: { isDone in
            guard transfer.isMove, !isDone, self.clipboard == nil else { return }
            let left = transfer.items.filter { FileManager.default.fileExists(atPath: $0.path) }
            if !left.isEmpty { self.clipboard = Clipboard(items: left, isCut: true) }
        }) { try transfer.run(progress: $0) }
    }

    func open(_ file: URL) {
        attempt { try FileOpener.open(file) }
    }

    func openTerminal(in folder: URL) {
        attempt { try FileOpener.openTerminal(in: folder) }
    }

    func setStarred(_ isStarred: Bool, for item: URL) {
        attempt { try starred.set(isStarred, for: item) }
    }

    func setBookmarked(_ isBookmarked: Bool, for folder: URL) {
        attempt {
            if isBookmarked { try bookmarks.add(folder) } else { try bookmarks.remove(folder) }
        }
    }

    func renameBookmark(_ folder: URL, to name: String) {
        attempt { try bookmarks.rename(folder, to: name) }
    }

    func setPermissions(_ permissions: Permissions, of item: URL, recursively: Bool = false) {
        attempt { try FileProperties.setPermissions(permissions, of: item, recursively: recursively) }
    }
}

#endif
