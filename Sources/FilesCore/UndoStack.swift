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

    /// Counts the changes recorded, to tell whether one was while another
    /// was being taken back.
    private var recorded = 0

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
        recorded += 1
    }

    /// A change being taken back, or made again, away from the stack: that
    /// may take long, and others may be recorded meanwhile.
    public struct Reversal: Sendable {

        fileprivate let change: FileChange

        fileprivate let isRedo: Bool

        fileprivate let recorded: Int

        /// Does it, on any thread. The stack hears of it by `finish`.
        public func run(progress: FileProgress? = nil) -> Outcome {
            UndoStack.revert(change, progress)
        }
    }

    /// Takes the newest change off the stack, to be taken back.
    public mutating func beginUndo() -> Reversal? {
        done.popLast().map { Reversal(change: $0, isRedo: false, recorded: recorded) }
    }

    /// Takes the change last taken back off the stack, to be made again.
    public mutating func beginRedo() -> Reversal? {
        undone.popLast().map { Reversal(change: $0, isRedo: true, recorded: recorded) }
    }

    /// Puts on the stack what came of a change being taken back or made
    /// again. What was taken back can't be made again if another change was
    /// made meanwhile.
    public mutating func finish(_ reversal: Reversal, _ outcome: Outcome) {
        let (forUndoing, forRedoing) = reversal.isRedo ? (outcome.reverted, outcome.left) : (outcome.left, outcome.reverted)
        if let forUndoing { done.append(forUndoing) }
        if let forRedoing, reversal.recorded == recorded { undone.append(forRedoing) }
    }

    /// Takes back the newest change. If only some of it can be, that much
    /// is, and the rest stays to be undone later; items that are gone are
    /// forgotten, so that they don't stand in the way of older changes.
    public mutating func undo() throws {
        guard let reversal = beginUndo() else { return }
        let outcome = reversal.run()
        finish(reversal, outcome)
        if let problem = outcome.problem { throw problem }
    }

    /// Makes the change last taken back again, as far as it can be.
    public mutating func redo() throws {
        guard let reversal = beginRedo() else { return }
        let outcome = reversal.run()
        finish(reversal, outcome)
        if let problem = outcome.problem { throw problem }
    }

    /// What came of taking a change back.
    public struct Outcome: Sendable {
        /// The change that puts things as they were before taking it back.
        public internal(set) var reverted: FileChange?
        /// The part of it still to take back.
        public internal(set) var left: FileChange?
        /// Why some of it wasn't: `CancellationError` if it was asked to
        /// stop.
        public internal(set) var problem: (any Error)?
    }

    /// Takes each item of a change back, going on past those that can't be,
    /// until it's asked to stop.
    ///
    /// - Parameter body: Throws `Failure.missing` for an item that's gone.
    private static func each<Item, Result>(
        _ items: [Item],
        reverted: ([Result]) -> FileChange,
        left: ([Item]) -> FileChange,
        progress: FileProgress?,
        _ body: (Item) throws -> Result
    ) -> Outcome {
        var results: [Result] = [], failed: [Item] = []
        var outcome = Outcome()
        for item in items {
            do {
                try progress?.check()
                results.append(try body(item))
                progress?.finishItem()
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

    private static func revert(_ change: FileChange, _ progress: FileProgress?) -> Outcome {
        switch change {
        case let .created(urls):
            // What was created goes to the trash rather than for good: it
            // may have been filled since.
            let trash = Trash.home()
            let present = urls.filter(FileOperations.isTaken)
            try? FileOperations.expectMoves(of: present, to: trash.files, progress)
            return each(present, reverted: { .trashed($0, trash) }, left: { .created($0) }, progress: progress) { url in
                progress?.begin(url.lastPathComponent)
                return Transfer(source: url, destination: try trash.trash(url, progress: progress))
            }
        case let .moved(transfers):
            // The last moved goes back first.
            let back = transfers.reversed().map { Transfer(source: $0.destination, destination: $0.source) }
            if back.allSatisfy({ $0.source.deletingLastPathComponent() == $0.destination.deletingLastPathComponent() }) {
                return revertNames(back)
            }
            for transfer in back {
                try? FileOperations.expectMoves(of: [transfer.source], to: transfer.destination.deletingLastPathComponent(), progress)
            }
            return each(back, reverted: { .moved($0) }, left: { .moved(Self.reversed($0)) }, progress: progress) { transfer in
                guard FileOperations.isTaken(transfer.source) else {
                    throw FileOperations.Failure.missing(transfer.source.lastPathComponent)
                }
                guard !FileOperations.isTaken(transfer.destination) else {
                    throw FileOperations.Failure.nameTaken(transfer.destination.lastPathComponent)
                }
                progress?.begin(transfer.source.lastPathComponent)
                try FileOperations.moveItem(transfer.source, to: transfer.destination, progress: progress)
                return transfer
            }
        case let .trashed(transfers, trash):
            let items = trash.items()
            for transfer in transfers {
                try? FileOperations.expectMoves(of: [transfer.destination], to: transfer.source.deletingLastPathComponent(), progress)
            }
            return each(transfers, reverted: { .restored($0, trash) }, left: { .trashed($0, trash) }, progress: progress) { transfer in
                // By their paths: the URL of a folder may end in a slash or not.
                guard let item = items.first(where: { $0.url.standardizedFileURL.path == transfer.destination.standardizedFileURL.path }) else {
                    throw FileOperations.Failure.missing(transfer.source.lastPathComponent)
                }
                return try trash.restore(item, progress: progress)
            }
        case let .restored(urls, trash):
            try? FileOperations.expectMoves(of: urls, to: trash.files, progress)
            return each(urls, reverted: { .trashed($0, trash) }, left: { .restored($0, trash) }, progress: progress) { url in
                guard FileOperations.isTaken(url) else {
                    throw FileOperations.Failure.missing(url.lastPathComponent)
                }
                progress?.begin(url.lastPathComponent)
                return Transfer(source: url, destination: try trash.trash(url, progress: progress))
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
