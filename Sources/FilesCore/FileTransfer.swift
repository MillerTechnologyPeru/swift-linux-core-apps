//
//  FileTransfer.swift
//  CoreApps
//

import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// What to do when an item is copied or moved to where another has its name.
public enum ConflictPolicy: Hashable, Sendable {
    /// Keep both, giving the newcomer a number: "Notes 2.txt".
    case keepBoth
    /// Put the newcomer in the other's place. The other goes for good.
    case replace
    /// Leave the newcomer where it was.
    case skip
}

/// An item that was copied or moved, and where it is now.
public struct Transfer: Hashable, Sendable {

    public var source: URL

    public var destination: URL

    public init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
    }
}

/// Renames as the system does it, for telling a place on another disk,
/// `EXDEV`, from other failures.
private func renamePath(_ path: String, _ other: String) -> Int32 {
    rename(path, other) == 0 ? 0 : errno
}

extension FileOperations {

    /// Whether a folder is another, or inside it, by whatever path.
    static func isFolder(_ folder: URL, within other: URL) -> Bool {
        // A link is an item of its own: only what leads to it is followed.
        let outer = other.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(other.lastPathComponent)
        return contains(outer, folder.resolvingSymlinksInPath()) || contains(other, folder)
    }

    private static func contains(_ outer: URL, _ inner: URL) -> Bool {
        let inner = inner.standardizedFileURL.pathComponents
        let outer = outer.standardizedFileURL.pathComponents
        return inner.count >= outer.count && Array(inner.prefix(outer.count)) == outer
    }

    /// Whether anything is at a place, even a link that leads nowhere.
    static func isTaken(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path) || isSymbolicLink(url)
    }

    /// The items whose names are taken in a folder, to ask about before
    /// they're copied or moved there. One that's in the folder already
    /// isn't: a copy of it goes beside it, and a move leaves it be.
    public static func conflicts(of items: [URL], in folder: URL) -> [URL] {
        items.filter { !isItem($0, in: folder) && isTaken(folder.appendingPathComponent($0.lastPathComponent)) }
    }

    /// Whether a folder is the one an item is in.
    private static func isItem(_ item: URL, in folder: URL) -> Bool {
        item.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
    }

    /// Where an item lands in a folder under a policy, or `nil` to skip it.
    /// Under `.replace`, something may be there to be replaced.
    private static func destination(for item: URL, in folder: URL, policy: ConflictPolicy) throws -> URL? {
        let name = item.lastPathComponent
        let target = folder.appendingPathComponent(name)
        guard isTaken(target) else { return target }
        switch policy {
        case .keepBoth:
            // The one there may have the name in other capitals.
            return folder.appendingPathComponent(FileName.unique(name, among: names(in: folder).union([name])))
        case .replace:
            // Replacing the folder an item is in would delete the item.
            guard !isFolder(item.deletingLastPathComponent(), within: target) else {
                throw Failure.replacesItsFolder(name)
            }
            return target
        case .skip:
            return nil
        }
    }

    /// Whether a path is a symbolic link, even one that leads nowhere.
    static func isSymbolicLink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    /// A hidden name in a folder, for an item on its way in or out.
    static func passingName(in folder: URL) -> URL {
        folder.appendingPathComponent(".\(UUID().uuidString).partial")
    }

    /// Gives an item that has all arrived its name. What's replaced goes
    /// only once the item is in its place.
    private static func settle(_ arrived: URL, at target: URL, replacing: Bool) throws {
        let manager = FileManager.default
        guard replacing, isTaken(target) else {
            return try manager.moveItem(at: arrived, to: target)
        }
        let old = passingName(in: target.deletingLastPathComponent())
        try manager.moveItem(at: target, to: old)
        do {
            try manager.moveItem(at: arrived, to: target)
        } catch {
            try? manager.moveItem(at: old, to: target)
            throw error
        }
        try? manager.removeItem(at: old)
    }

    /// Copies an item under a hidden name first, so that a copy that fails
    /// leaves neither half a file nor anything missing.
    private static func copyItem(_ item: URL, to target: URL, replacing: Bool, progress: FileProgress?) throws {
        let partial = passingName(in: target.deletingLastPathComponent())
        do {
            try TreeCopy(progress: progress).copy(item, to: partial)
            try settle(partial, at: target, replacing: replacing)
        } catch {
            TreeCopy.discard(partial)
            throw error
        }
    }

    /// Moves an item, to another disk too: there it's copied, and deleted
    /// where it was only once the copy is whole.
    static func moveItem(_ item: URL, to target: URL, replacing: Bool = false, progress: FileProgress? = nil) throws {
        let manager = FileManager.default
        let passing = passingName(in: target.deletingLastPathComponent())
        let problem = renamePath(item.path, passing.path)
        if problem != 0 {
            if problem == EXDEV {
                try copyItem(item, to: target, replacing: replacing, progress: progress)
                do {
                    try manager.removeItem(at: item)
                } catch {
                    throw Failure.originalStays(item.lastPathComponent)
                }
                return
            }
            // Says why in words.
            try manager.moveItem(at: item, to: passing)
        }
        do {
            try settle(passing, at: target, replacing: replacing)
        } catch {
            try? manager.moveItem(at: passing, to: item)
            throw error
        }
    }

    /// Gives items other names, all of them or none. They go through names
    /// of their own first, so that swapping two names, or shifting a
    /// numbered run by one, can't collide half way.
    static func rename(_ transfers: [Transfer]) throws {
        let manager = FileManager.default
        var staged: [(passing: URL, transfer: Transfer)] = []
        var settled = 0
        do {
            for transfer in transfers {
                let passing = passingName(in: transfer.source.deletingLastPathComponent())
                try manager.moveItem(at: transfer.source, to: passing)
                staged.append((passing, transfer))
            }
            for (passing, transfer) in staged {
                guard !isTaken(transfer.destination) else {
                    throw Failure.nameTaken(transfer.destination.lastPathComponent)
                }
                try manager.moveItem(at: passing, to: transfer.destination)
                settled += 1
            }
        } catch {
            for (passing, transfer) in staged.prefix(settled) {
                try? manager.moveItem(at: transfer.destination, to: passing)
            }
            for (passing, transfer) in staged {
                try? manager.moveItem(at: passing, to: transfer.source)
            }
            throw error
        }
    }

    /// Stops a folder from being put inside itself, before anything is
    /// changed: copied there, it would never finish.
    private static func checkNoneHolds(_ folder: URL, _ items: [URL]) throws {
        if let item = items.first(where: { isFolder(folder, within: $0) }) {
            throw Failure.intoItself(item.lastPathComponent)
        }
    }

    /// Tells how much there is to copy of some items.
    private static func expectCopies(of items: [URL], _ progress: FileProgress?) throws {
        guard let progress else { return }
        progress.expect(items: items.count)
        for item in items { progress.expect(bytes: try TreeCopy.size(of: item, progress: progress)) }
    }

    /// Tells how much there is to copy for moving some items: of those that
    /// are on another disk, all they hold.
    static func expectMoves(of items: [URL], to folder: URL, _ progress: FileProgress?) throws {
        guard let progress else { return }
        progress.expect(items: items.count)
        for item in items where TreeCopy.isElsewhere(item, than: folder) {
            progress.expect(bytes: try TreeCopy.size(of: item, progress: progress))
        }
    }

    /// What's done about each of several items on their way into a folder.
    private struct Policies {

        let policy: ConflictPolicy

        let choices: [URL: ConflictPolicy]

        /// The names that came in with the items, which the rest of them
        /// don't replace: two may have the same one.
        private var arrived: Set<String> = []

        init(_ policy: ConflictPolicy, _ choices: [URL: ConflictPolicy]) {
            self.policy = policy
            self.choices = choices
        }

        func policy(for item: URL) -> ConflictPolicy {
            let policy = choices[item] ?? policy
            return policy == .replace && arrived.contains(item.lastPathComponent.lowercased()) ? .keepBoth : policy
        }

        mutating func add(_ target: URL) {
            arrived.insert(target.lastPathComponent.lowercased())
        }
    }

    /// Copies items into a folder, folders with all they hold.
    ///
    /// - Parameters:
    ///   - policy: What to do about an item whose name is taken.
    ///   - choices: What to do instead about some of the items.
    /// - Returns: What was copied, without the items that were skipped.
    /// - Throws: A `PartialChange` if some had been copied.
    @discardableResult
    public static func copy(
        _ items: [URL], to folder: URL, policy: ConflictPolicy = .keepBoth, choices: [URL: ConflictPolicy] = [:],
        progress: FileProgress? = nil
    ) throws -> [Transfer] {
        try checkNoneHolds(folder, items)
        var policies = Policies(policy, choices)
        try expectCopies(of: items.filter { !isSkipped($0, in: folder, policies.policy(for: $0)) }, progress)
        return try each(items, as: { .created($0.map(\.destination)) }, progress: progress) { item in
            let sameFolder = isItem(item, in: folder)
            // Replacing an item with itself would only delete it.
            let policy = sameFolder ? .keepBoth : policies.policy(for: item)
            guard let target = try destination(for: item, in: folder, policy: policy) else { return nil }
            progress?.begin(item.lastPathComponent)
            try copyItem(item, to: target, replacing: policy == .replace, progress: progress)
            policies.add(target)
            return Transfer(source: item, destination: target)
        }
    }

    /// Whether an item is to be left where it is, which is no work.
    private static func isSkipped(_ item: URL, in folder: URL, _ policy: ConflictPolicy) -> Bool {
        policy == .skip && !conflicts(of: [item], in: folder).isEmpty
    }

    /// Moves items into a folder.
    ///
    /// - Parameters:
    ///   - policy: What to do about an item whose name is taken.
    ///   - choices: What to do instead about some of the items.
    /// - Returns: What was moved, without the items that were skipped or
    ///   were in the folder already.
    /// - Throws: A `PartialChange` if some had been moved.
    @discardableResult
    public static func move(
        _ items: [URL], to folder: URL, policy: ConflictPolicy = .keepBoth, choices: [URL: ConflictPolicy] = [:],
        progress: FileProgress? = nil
    ) throws -> [Transfer] {
        try checkNoneHolds(folder, items)
        var policies = Policies(policy, choices)
        try expectMoves(of: items.filter { !isSkipped($0, in: folder, policies.policy(for: $0)) }, to: folder, progress)
        return try each(items, as: { .moved($0) }, progress: progress) { item in
            guard !isItem(item, in: folder) else { return nil }
            let policy = policies.policy(for: item)
            guard let target = try destination(for: item, in: folder, policy: policy) else { return nil }
            progress?.begin(item.lastPathComponent)
            try moveItem(item, to: target, replacing: policy == .replace, progress: progress)
            policies.add(target)
            return Transfer(source: item, destination: target)
        }
    }

    /// Copies items beside themselves.
    @discardableResult
    public static func duplicate(_ items: [URL], progress: FileProgress? = nil) throws -> [Transfer] {
        try expectCopies(of: items, progress)
        return try each(items, as: { .created($0.map(\.destination)) }, progress: progress) { item in
            let folder = item.deletingLastPathComponent()
            guard let target = try destination(for: item, in: folder, policy: .keepBoth) else { return nil }
            progress?.begin(item.lastPathComponent)
            try copyItem(item, to: target, replacing: false, progress: progress)
            return Transfer(source: item, destination: target)
        }
    }

    /// Makes a symbolic link to each of several items, in a folder.
    ///
    /// - Returns: The links.
    @discardableResult
    public static func links(to items: [URL], in folder: URL) throws -> [URL] {
        try each(items, as: { .created($0) }) { try link(to: $0, in: folder) }
    }

    /// Makes a symbolic link to an item, in a folder: "Link to Notes.txt".
    ///
    /// - Returns: The link.
    @discardableResult
    public static func link(to item: URL, in folder: URL) throws -> URL {
        let name = FileName.unique("Link to " + item.lastPathComponent, among: names(in: folder))
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: item)
        return url
    }

    /// Makes an empty file in a folder, or a copy of a template.
    ///
    /// - Returns: The new file.
    @discardableResult
    public static func createFile(named name: String = "New Document.txt", in folder: URL, from template: URL? = nil) throws -> URL {
        let name = FileName.cleaned(name)
        if let problem = FileName.problem(with: name) { throw problem }
        let url = folder.appendingPathComponent(FileName.unique(name, among: names(in: folder)))
        if let template {
            try FileManager.default.copyItem(at: template, to: url)
        } else {
            try Data().write(to: url, options: .withoutOverwriting)
        }
        return url
    }

    /// Deletes items for good, folders with all they hold. Asked to stop,
    /// it does so between two of them.
    public static func deletePermanently(_ items: [URL], progress: FileProgress? = nil) throws {
        progress?.expect(items: items.count)
        for item in items {
            try progress?.check()
            progress?.begin(item.lastPathComponent)
            try FileManager.default.removeItem(at: item)
            progress?.finishItem()
        }
    }

    /// The templates for new documents: the files in the user's Templates
    /// folder, by name.
    public static func templates(in folder: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? []
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
