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

    /// Where an item lands in a folder under a policy, or `nil` to skip it.
    /// Under `.replace`, something may be there to be replaced.
    private static func destination(for item: URL, in folder: URL, policy: ConflictPolicy) throws -> URL? {
        let name = item.lastPathComponent
        let target = folder.appendingPathComponent(name)
        guard isTaken(target) else { return target }
        switch policy {
        case .keepBoth:
            return folder.appendingPathComponent(FileName.unique(name, among: names(in: folder)))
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
    private static func passingName(in folder: URL) -> URL {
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
    private static func copyItem(_ item: URL, to target: URL, replacing: Bool) throws {
        let partial = passingName(in: target.deletingLastPathComponent())
        do {
            try FileManager.default.copyItem(at: item, to: partial)
            try settle(partial, at: target, replacing: replacing)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw error
        }
    }

    /// Moves an item, to another disk too: there it's copied, and deleted
    /// where it was only once the copy is whole.
    static func moveItem(_ item: URL, to target: URL, replacing: Bool = false) throws {
        let manager = FileManager.default
        let passing = passingName(in: target.deletingLastPathComponent())
        let problem = renamePath(item.path, passing.path)
        if problem != 0 {
            if problem == EXDEV {
                try copyItem(item, to: target, replacing: replacing)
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

    /// Copies items into a folder, folders with all they hold.
    ///
    /// - Returns: What was copied, without the items that were skipped.
    /// - Throws: A `PartialChange` if some had been copied.
    @discardableResult
    public static func copy(_ items: [URL], to folder: URL, policy: ConflictPolicy = .keepBoth) throws -> [Transfer] {
        try checkNoneHolds(folder, items)
        return try each(items, as: { .created($0.map(\.destination)) }) { item in
            let sameFolder = item.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path
            // Replacing an item with itself would only delete it.
            guard let target = try destination(for: item, in: folder, policy: sameFolder ? .keepBoth : policy) else {
                return nil
            }
            try copyItem(item, to: target, replacing: policy == .replace && !sameFolder)
            return Transfer(source: item, destination: target)
        }
    }

    /// Moves items into a folder.
    ///
    /// - Returns: What was moved, without the items that were skipped or
    ///   were in the folder already.
    /// - Throws: A `PartialChange` if some had been moved.
    @discardableResult
    public static func move(_ items: [URL], to folder: URL, policy: ConflictPolicy = .keepBoth) throws -> [Transfer] {
        try checkNoneHolds(folder, items)
        return try each(items, as: { .moved($0) }) { item in
            guard item.deletingLastPathComponent().standardizedFileURL != folder.standardizedFileURL else {
                return nil
            }
            guard let target = try destination(for: item, in: folder, policy: policy) else {
                return nil
            }
            try moveItem(item, to: target, replacing: policy == .replace)
            return Transfer(source: item, destination: target)
        }
    }

    /// Copies items beside themselves.
    @discardableResult
    public static func duplicate(_ items: [URL]) throws -> [Transfer] {
        try each(items, as: { .created($0.map(\.destination)) }) { item in
            try copy([item], to: item.deletingLastPathComponent()).first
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

    /// Deletes items for good, folders with all they hold.
    public static func deletePermanently(_ items: [URL]) throws {
        for item in items {
            try FileManager.default.removeItem(at: item)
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
