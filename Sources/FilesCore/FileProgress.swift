//
//  FileProgress.swift
//  CoreApps
//

import Foundation

/// How far a change to files has got, and whether to go on with it: shared
/// by the thread that makes the change and the one that shows it.
public final class FileProgress: @unchecked Sendable {

    public struct State: Hashable, Sendable {

        /// The item being worked on.
        public var name: String?

        /// How much has been copied, of how much there is to. Nothing is
        /// for a change that copies nothing, as a move within a disk.
        public var bytes: Int64 = 0

        public var totalBytes: Int64 = 0

        /// How many items are finished, a folder with all it holds being
        /// one.
        public var items = 0

        public var totalItems = 0

        public init() { }

        /// How much is done, from 0 to 1, or `nil` when that can't be told.
        public var fraction: Double? {
            if totalBytes > 0 { return min(1, Double(bytes) / Double(totalBytes)) }
            if totalItems > 1 { return min(1, Double(items) / Double(totalItems)) }
            return nil
        }
    }

    private let lock = NSLock()

    private var current = State()

    private var cancelled = false

    /// Called after each step, on the thread making the change.
    private let stepped: (@Sendable (FileProgress) -> Void)?

    public init(stepped: (@Sendable (FileProgress) -> Void)? = nil) {
        self.stepped = stepped
    }

    public var state: State {
        lock.withLock { current }
    }

    /// Asks for the change to stop. Items finished by then stay so, and the
    /// one being worked on is left as it was.
    public func cancel() {
        lock.withLock { cancelled = true }
    }

    public var isCancelled: Bool {
        lock.withLock { cancelled }
    }

    /// Stops the change here if it was asked to.
    ///
    /// - Throws: `CancellationError`.
    func check() throws {
        if isCancelled { throw CancellationError() }
    }

    private func update(_ body: (inout State) -> Void) {
        lock.withLock { body(&current) }
        stepped?(self)
    }

    /// Adds to what there is to do.
    func expect(items: Int = 0, bytes: Int64 = 0) {
        update {
            $0.totalItems += items
            $0.totalBytes += bytes
        }
    }

    func begin(_ name: String) {
        update { $0.name = name }
    }

    func copied(_ bytes: Int64) {
        update { $0.bytes += bytes }
    }

    func finishItem() {
        update { $0.items += 1 }
    }
}
