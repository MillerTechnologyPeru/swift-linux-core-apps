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

    @Published var undoStack = UndoStack()

    /// What went wrong with the last change, shown until dismissed.
    @Published var failure: String?

    /// Counts the changes made, so listings are read again.
    @Published var changes = 0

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

    /// Makes a change, remembering it for undoing and showing why if it
    /// can't be made. One that stops part way is remembered as far as it
    /// got.
    func perform(_ body: () throws -> FileChange?) {
        do {
            if let change = try body() {
                undoStack.record(change)
                follow(change)
            }
        } catch let partial as PartialChange {
            undoStack.record(partial.change)
            follow(partial.change)
            failure = partial.localizedDescription
        } catch {
            failure = error.localizedDescription
        }
        changes += 1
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

    func undo() {
        let count = undoStack.undone.count
        do { try undoStack.undo() } catch { failure = error.localizedDescription }
        if undoStack.undone.count > count, let change = undoStack.undone.last { follow(change) }
        changes += 1
    }

    func redo() {
        let count = undoStack.done.count
        do { try undoStack.redo() } catch { failure = error.localizedDescription }
        if undoStack.done.count > count, let change = undoStack.done.last { follow(change) }
        changes += 1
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
        perform { try FileOperations.moveToTrash(items) }
    }

    func deletePermanently(_ items: [URL]) {
        attempt { try FileOperations.deletePermanently(items) }
    }

    func duplicate(_ items: [URL]) {
        perform { .created(try FileOperations.duplicate(items).map(\.destination)) }
    }

    func link(_ items: [URL], in folder: URL) {
        perform { .created(try FileOperations.links(to: items, in: folder)) }
    }

    func compress(_ items: [URL]) {
        perform { .created([try Archive.compress(items)]) }
    }

    func extract(_ archive: URL) {
        perform { .created([try Archive.extract(archive)]) }
    }

    func copy(_ items: [URL]) {
        clipboard = Clipboard(items: items, isCut: false)
    }

    func cut(_ items: [URL]) {
        clipboard = Clipboard(items: items, isCut: true)
    }

    /// Puts what's on the clipboard into a folder. Items that were cut are
    /// moved, and leave the clipboard; any that couldn't be stay on it.
    func paste(into folder: URL) {
        guard let clipboard else { return }
        var failed = true
        perform {
            if clipboard.isCut {
                defer {
                    let left = clipboard.items.filter { FileManager.default.fileExists(atPath: $0.path) }
                    self.clipboard = failed && !left.isEmpty ? Clipboard(items: left, isCut: true) : nil
                }
                let moved = try FileOperations.move(clipboard.items, to: folder)
                failed = false
                return .moved(moved)
            }
            return .created(try FileOperations.copy(clipboard.items, to: folder).map(\.destination))
        }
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
