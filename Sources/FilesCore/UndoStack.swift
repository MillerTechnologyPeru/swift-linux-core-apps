//
//  UndoStack.swift
//  CoreApps
//

import Foundation

/// A change the file manager made, as what it takes to take it back.
public enum FileChange: Hashable, Sendable {
    /// Items now exist that didn't: copies, links, new folders and files.
    case created([URL])
    /// Items are somewhere else, or have other names.
    case moved([Transfer])
    /// Items went to a trash.
    case trashed([Transfer], Trash)
    /// Items came back from a trash, to where they were.
    case restored([URL], Trash)

    /// What the change did, for a menu: "Undo Rename".
    public var name: String {
        switch self {
        case .created: "Create"
        case let .moved(transfers):
            transfers.count == 1 && transfers[0].source.deletingLastPathComponent() == transfers[0].destination.deletingLastPathComponent()
                ? "Rename" : "Move"
        case .trashed: "Move to Trash"
        case .restored: "Restore"
        }
    }
}

/// The changes made, newest last, and the ones taken back.
public struct UndoStack: Sendable {

    public private(set) var done: [FileChange] = []

    public private(set) var undone: [FileChange] = []

    /// How many changes are remembered.
    public var limit: Int

    public init(limit: Int = 50) {
        self.limit = limit
    }

    public var canUndo: Bool { !done.isEmpty }

    public var canRedo: Bool { !undone.isEmpty }

    /// The name of the change undoing would take back.
    public var undoName: String? { done.last?.name }

    public var redoName: String? { undone.last?.name }

    /// Remembers a change just made. What was taken back can no longer be
    /// made again.
    public mutating func record(_ change: FileChange) {
        switch change {
        case let .created(urls) where urls.isEmpty: return
        case let .moved(transfers) where transfers.isEmpty: return
        case let .trashed(transfers, _) where transfers.isEmpty: return
        case let .restored(urls, _) where urls.isEmpty: return
        default: break
        }
        done.append(change)
        if done.count > limit { done.removeFirst(done.count - limit) }
        undone.removeAll()
    }

    /// Takes back the newest change. If only some of it can be, that much
    /// is, and the rest stays to be undone later; items that are gone are
    /// forgotten, so that they don't stand in the way of older changes.
    public mutating func undo() throws {
        guard let change = done.popLast() else { return }
        let outcome = Self.revert(change)
        if let left = outcome.left { done.append(left) }
        if let reverted = outcome.reverted { undone.append(reverted) }
        if let problem = outcome.problem { throw problem }
    }

    /// Makes the change last taken back again, as far as it can be.
    public mutating func redo() throws {
        guard let change = undone.popLast() else { return }
        let outcome = Self.revert(change)
        if let left = outcome.left { undone.append(left) }
        if let reverted = outcome.reverted { done.append(reverted) }
        if let problem = outcome.problem { throw problem }
    }

    /// What came of taking a change back.
    private struct Outcome {
        /// The change that puts things as they were before taking it back.
        var reverted: FileChange?
        /// The part of it still to take back.
        var left: FileChange?
        var problem: (any Error)?
    }

    /// Takes each item of a change back, going on past those that can't be.
    ///
    /// - Parameter body: Throws `Failure.missing` for an item that's gone.
    private static func each<Item, Result>(
        _ items: [Item],
        reverted: ([Result]) -> FileChange,
        left: ([Item]) -> FileChange,
        _ body: (Item) throws -> Result
    ) -> Outcome {
        var results: [Result] = [], failed: [Item] = []
        var outcome = Outcome()
        for item in items {
            do {
                results.append(try body(item))
            } catch {
                outcome.problem = outcome.problem ?? error
                if case FileOperations.Failure.missing? = error as? FileOperations.Failure { continue }
                failed.append(item)
            }
        }
        if !results.isEmpty { outcome.reverted = reverted(results) }
        if !failed.isEmpty { outcome.left = left(failed) }
        return outcome
    }

    private static func revert(_ change: FileChange) -> Outcome {
        switch change {
        case let .created(urls):
            // What was created goes to the trash rather than for good: it
            // may have been filled since.
            let trash = Trash.home()
            return each(urls.filter(FileOperations.isTaken), reverted: { .trashed($0, trash) }, left: { .created($0) }) { url in
                Transfer(source: url, destination: try trash.trash(url))
            }
        case let .moved(transfers):
            // The last moved goes back first.
            let back = transfers.reversed().map { Transfer(source: $0.destination, destination: $0.source) }
            if back.allSatisfy({ $0.source.deletingLastPathComponent() == $0.destination.deletingLastPathComponent() }) {
                return revertNames(back)
            }
            return each(back, reverted: { .moved($0) }, left: { .moved(Self.reversed($0)) }) { transfer in
                guard FileOperations.isTaken(transfer.source) else {
                    throw FileOperations.Failure.missing(transfer.source.lastPathComponent)
                }
                guard !FileOperations.isTaken(transfer.destination) else {
                    throw FileOperations.Failure.nameTaken(transfer.destination.lastPathComponent)
                }
                try FileOperations.moveItem(transfer.source, to: transfer.destination)
                return transfer
            }
        case let .trashed(transfers, trash):
            let items = trash.items()
            return each(transfers, reverted: { .restored($0, trash) }, left: { .trashed($0, trash) }) { transfer in
                // By their paths: the URL of a folder may end in a slash or not.
                guard let item = items.first(where: { $0.url.standardizedFileURL.path == transfer.destination.standardizedFileURL.path }) else {
                    throw FileOperations.Failure.missing(transfer.source.lastPathComponent)
                }
                return try trash.restore(item)
            }
        case let .restored(urls, trash):
            return each(urls, reverted: { .trashed($0, trash) }, left: { .restored($0, trash) }) { url in
                guard FileOperations.isTaken(url) else {
                    throw FileOperations.Failure.missing(url.lastPathComponent)
                }
                return Transfer(source: url, destination: try trash.trash(url))
            }
        }
    }

    /// Gives items their old names, together: they may have traded them.
    private static func revertNames(_ back: [Transfer]) -> Outcome {
        let present = back.filter { FileOperations.isTaken($0.source) }
        var outcome = Outcome()
        if let gone = back.first(where: { !FileOperations.isTaken($0.source) }) {
            outcome.problem = FileOperations.Failure.missing(gone.source.lastPathComponent)
        }
        guard !present.isEmpty else { return outcome }
        do {
            try FileOperations.rename(present)
            outcome.reverted = .moved(present)
        } catch {
            outcome.problem = error
            outcome.left = .moved(reversed(present))
        }
        return outcome
    }

    /// The moves that moving back was of.
    private static func reversed(_ back: [Transfer]) -> [Transfer] {
        back.reversed().map { Transfer(source: $0.destination, destination: $0.source) }
    }
}
