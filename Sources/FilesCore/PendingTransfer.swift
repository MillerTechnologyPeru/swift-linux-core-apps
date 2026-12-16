//
//  PendingTransfer.swift
//  CoreApps
//

import Foundation

/// Items to be copied or moved into a folder, with what to do about each
/// whose name is taken there. That's asked before any is touched, so that
/// nothing waits half way for an answer.
public struct PendingTransfer: Hashable, Sendable, Identifiable {

    public let id = UUID()

    public let items: [URL]

    public let folder: URL

    /// Whether the items are moved rather than copied.
    public let isMove: Bool

    /// The items still to ask about, first to last.
    public private(set) var conflicts: [URL]

    /// What was answered about the others.
    public private(set) var choices: [URL: ConflictPolicy] = [:]

    public init(_ items: [URL], to folder: URL, isMove: Bool) {
        self.items = items
        self.folder = folder
        self.isMove = isMove
        self.conflicts = FileOperations.conflicts(of: items, in: folder)
    }

    /// What's in the place of an item to ask about.
    public func existing(for item: URL) -> URL {
        folder.appendingPathComponent(item.lastPathComponent)
    }

    /// Takes the answer about the first item to ask about, or about all
    /// that are left.
    public mutating func answer(_ policy: ConflictPolicy, forAll: Bool = false) {
        for item in conflicts.prefix(forAll ? conflicts.count : 1) { choices[item] = policy }
        conflicts.removeFirst(forAll ? conflicts.count : min(1, conflicts.count))
    }

    /// Copies or moves the items. One whose name was taken since keeps both.
    ///
    /// - Throws: A `PartialChange` if some had been.
    public func run(progress: FileProgress? = nil) throws -> FileChange {
        if isMove {
            return .moved(try FileOperations.move(items, to: folder, choices: choices, progress: progress))
        }
        return .created(try FileOperations.copy(items, to: folder, choices: choices, progress: progress).map(\.destination))
    }
}
