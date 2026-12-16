//
//  PartialChange.swift
//  CoreApps
//

import Foundation

/// A change to several items that stopped part way: what had been done by
/// then, which can still be undone, and why the rest wasn't.
public struct PartialChange: Error, Sendable {

    public var change: FileChange

    public var reason: any Error

    public init(_ change: FileChange, reason: any Error) {
        self.change = change
        self.reason = reason
    }
}

extension PartialChange: LocalizedError {

    public var errorDescription: String? { reason.localizedDescription }
}

extension FileOperations {

    /// Does something to each of several items, until it's asked to stop. A
    /// failure after the first is thrown with what was done before it.
    ///
    /// - Parameters:
    ///   - change: What the results amount to.
    ///   - body: Gives `nil` for an item there was nothing to do for.
    static func each<Item, Result>(
        _ items: [Item],
        as change: ([Result]) -> FileChange,
        progress: FileProgress? = nil,
        _ body: (Item) throws -> Result?
    ) throws -> [Result] {
        var done: [Result] = []
        for item in items {
            do {
                try progress?.check()
                if let result = try body(item) { done.append(result) }
                progress?.finishItem()
            } catch {
                guard !done.isEmpty else { throw error }
                throw PartialChange(change(done), reason: error)
            }
        }
        return done
    }
}
