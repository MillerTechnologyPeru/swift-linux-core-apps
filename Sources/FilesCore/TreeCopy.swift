//
//  TreeCopy.swift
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

/// Copies an item with all it holds, telling how far it has got and
/// stopping when asked to: Foundation's copying does neither.
///
/// Contents are shared with the original where the disk can do that, which
/// takes no time and no space. Permissions, dates and extended attributes
/// are kept where the disk has them, as FAT doesn't.
struct TreeCopy {

    /// Why an item couldn't be copied.
    struct Problem: LocalizedError, Hashable {

        var name: String

        var reason: String

        var errorDescription: String? { "“\(name)” couldn't be copied: \(reason)." }
    }

    /// A path as the system has it. A name needn't be text, and one that
    /// isn't must not be lost.
    private struct Path {

        /// Ends in a zero.
        var bytes: [CChar]

        init(_ url: URL) {
            bytes = url.withUnsafeFileSystemRepresentation { path in
                path.map { Array(UnsafeBufferPointer(start: $0, count: strlen($0) + 1)) } ?? [0]
            }
        }

        private init(bytes: [CChar]) {
            self.bytes = bytes
        }

        func appending(_ name: [CChar]) -> Path {
            Path(bytes: bytes.dropLast() + [CChar(UInt8(ascii: "/"))] + name)
        }

        /// What went wrong with the item, from `errno`.
        func problem(_ code: Int32 = errno) -> Problem {
            let name = bytes.dropLast().split(separator: CChar(UInt8(ascii: "/"))).last ?? []
            return Problem(name: String(decoding: name.map(UInt8.init(bitPattern:)), as: UTF8.self), reason: String(cString: strerror(code)))
        }

        func status() throws -> stat {
            var status = stat()
            guard lstat(bytes, &status) == 0 else { throw problem() }
            return status
        }

        /// The names in a folder, each ending in a zero.
        func names() throws -> [[CChar]] {
            guard let folder = opendir(bytes) else { throw problem() }
            defer { closedir(folder) }
            let start = MemoryLayout<dirent>.offset(of: \.d_name)!
            var names: [[CChar]] = []
            while true {
                errno = 0
                guard let entry = readdir(folder) else {
                    guard errno == 0 else { throw problem() }
                    return names
                }
                let name = UnsafeRawPointer(entry).advanced(by: start).assumingMemoryBound(to: CChar.self)
                guard strcmp(name, ".") != 0, strcmp(name, "..") != 0 else { continue }
                names.append(Array(UnsafeBufferPointer(start: name, count: strlen(name) + 1)))
            }
        }
    }

    let progress: FileProgress?

    /// Copies an item to where nothing is. What was copied before a failure
    /// is left there.
    func copy(_ item: URL, to target: URL) throws {
        try copy(Path(item), to: Path(target))
    }

    private func copy(_ source: Path, to target: Path) throws {
        try progress?.check()
        let status = try source.status()
        switch status.st_mode & S_IFMT {
        case S_IFDIR:
            // Only its owner sees into it until it has its permissions.
            guard mkdir(target.bytes, 0o700) == 0 else { throw target.problem() }
            for name in try source.names() {
                try copy(source.appending(name), to: target.appending(name))
            }
            // Last, as it may not be one to write in, and writing in it
            // changes its date.
            copyFolderAttributes(source, to: target)
        case S_IFLNK:
            var destination = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
            guard readlink(source.bytes, &destination, destination.count - 1) >= 0 else { throw source.problem() }
            guard symlink(destination, target.bytes) == 0 else { throw target.problem() }
        case S_IFREG:
            try copyFile(source, to: target, size: Int64(status.st_size))
        default:
            // A pipe or a socket has no contents to copy.
            var problem = source.problem()
            problem.reason = "it's neither a file nor a folder"
            throw problem
        }
    }

    // MARK: Looking

    /// How much there is to copy of an item, with all it holds.
    static func size(of item: URL, progress: FileProgress? = nil) throws -> Int64 {
        func size(_ path: Path) throws -> Int64 {
            try progress?.check()
            // What can't be looked at fails when it's copied, if it is.
            guard let status = try? path.status() else { return 0 }
            switch status.st_mode & S_IFMT {
            case S_IFREG: return Int64(status.st_size)
            case S_IFDIR: return try ((try? path.names()) ?? []).reduce(0) { try $0 + size(path.appending($1)) }
            default: return 0
            }
        }
        return try size(Path(item))
    }

    /// Whether an item is on another disk than a folder, so that moving it
    /// there copies it. The folder needn't have been made yet.
    static func isElsewhere(_ item: URL, than folder: URL) -> Bool {
        guard let source = try? Path(item).status() else { return false }
        var folder = folder.standardizedFileURL
        var status = stat()
        while stat(folder.path, &status) != 0 {
            guard folder.path != "/" else { return false }
            folder.deleteLastPathComponent()
        }
        return status.st_dev != source.st_dev
    }

    // MARK: Clearing up

    /// Deletes a copy that wasn't finished, with the folders in it that
    /// aren't to be written in, which keep what they hold otherwise.
    static func discard(_ copy: URL) {
        if (try? FileManager.default.removeItem(at: copy)) != nil { return }
        func unlock(_ path: Path) {
            guard let status = try? path.status(), status.st_mode & S_IFMT == S_IFDIR else { return }
            chmod(path.bytes, 0o700)
            for name in (try? path.names()) ?? [] { unlock(path.appending(name)) }
        }
        unlock(Path(copy))
        try? FileManager.default.removeItem(at: copy)
    }
}

#if canImport(Darwin)

extension TreeCopy {

    /// What a file's copying tells as it goes.
    private final class Report {

        let progress: FileProgress?

        var copied: Int64 = 0

        init(progress: FileProgress?) {
            self.progress = progress
        }
    }

    private func copyFile(_ source: Path, to target: Path, size: Int64) throws {
        let report = Report(progress: progress)
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        let callback: copyfile_callback_t = { what, stage, state, _, _, context in
            guard what == COPYFILE_COPY_DATA, let context else { return COPYFILE_CONTINUE }
            let report = Unmanaged<Report>.fromOpaque(context).takeUnretainedValue()
            guard stage != COPYFILE_ERR else { return COPYFILE_QUIT }
            var copied: off_t = 0
            copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
            if copied > report.copied {
                report.progress?.copied(copied - report.copied)
                report.copied = copied
            }
            return report.progress?.isCancelled == true ? COPYFILE_QUIT : COPYFILE_CONTINUE
        }
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(report).toOpaque())
        let result = withExtendedLifetime(report) {
            copyfile(source.bytes, target.bytes, state, copyfile_flags_t(COPYFILE_ALL | COPYFILE_CLONE))
        }
        guard result == 0 else {
            let code = errno
            try progress?.check()
            throw source.problem(code)
        }
        // One whose contents are shared tells nothing.
        if size > report.copied { progress?.copied(size - report.copied) }
    }

    private func copyFolderAttributes(_ source: Path, to target: Path) {
        _ = copyfile(source.bytes, target.bytes, nil, copyfile_flags_t(COPYFILE_METADATA | COPYFILE_NOFOLLOW))
    }
}

#else

/// Calls of the C library's that Swift's module of it leaves out. One that's
/// missing is done without.
private enum Calls {

    typealias List = @convention(c) (Int32, UnsafeMutablePointer<CChar>?, Int) -> Int
    typealias Get = @convention(c) (Int32, UnsafePointer<CChar>, UnsafeMutableRawPointer?, Int) -> Int
    typealias Set = @convention(c) (Int32, UnsafePointer<CChar>, UnsafeRawPointer?, Int, Int32) -> Int32
    typealias Control = @convention(c) (Int32, UInt, Int32) -> Int32

    private static func find<Call>(_ name: String, as type: Call.Type) -> Call? {
        dlsym(dlopen(nil, RTLD_NOW), name).map { unsafeBitCast($0, to: type) }
    }

    static let listAttributes = find("flistxattr", as: List.self)
    static let getAttribute = find("fgetxattr", as: Get.self)
    static let setAttribute = find("fsetxattr", as: Set.self)
    static let control = find("ioctl", as: Control.self)

    /// Has a file share another's contents: `FICLONE`.
    static let clone: UInt = 0x4004_9409
}

extension TreeCopy {

    private func copyFile(_ source: Path, to target: Path, size: Int64) throws {
        let input = open(source.bytes, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard input >= 0 else { throw source.problem() }
        defer { close(input) }
        // Only its owner sees into it until it has its permissions.
        let output = open(target.bytes, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard output >= 0 else { throw target.problem() }
        do {
            if let control = Calls.control, size > 0, control(output, Calls.clone, input) == 0 {
                progress?.copied(size)
            } else {
                try copyContents(of: input, to: output, source, target)
            }
            copyAttributes(of: input, to: output)
        } catch {
            close(output)
            throw error
        }
        // A disk over the network may say only now that it's full.
        guard close(output) == 0 else { throw target.problem() }
    }

    private func copyContents(of input: Int32, to output: Int32, _ source: Path, _ target: Path) throws {
        let size = 1 << 20
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        while true {
            try progress?.check()
            let count = read(input, buffer, size)
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw source.problem() }
            guard count > 0 else { return }
            var written = 0
            while written < count {
                let more = write(output, buffer + written, count - written)
                if more < 0, errno == EINTR { continue }
                guard more >= 0 else { throw target.problem() }
                written += more
            }
            progress?.copied(Int64(count))
        }
    }

    private func copyFolderAttributes(_ source: Path, to target: Path) {
        let input = open(source.bytes, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        guard input >= 0 else { return }
        defer { close(input) }
        let output = open(target.bytes, O_RDONLY | O_CLOEXEC | O_DIRECTORY)
        guard output >= 0 else { return }
        defer { close(output) }
        copyAttributes(of: input, to: output)
    }

    /// Gives a copy the original's extended attributes, permissions and
    /// dates, as far as its disk has them.
    private func copyAttributes(of input: Int32, to output: Int32) {
        copyExtendedAttributes(of: input, to: output)
        var status = stat()
        guard fstat(input, &status) == 0 else { return }
        // A program that runs as its owner would run as someone else.
        let isOwn = status.st_uid == geteuid()
        _ = fchmod(output, status.st_mode & (isOwn ? 0o7777 : 0o1777))
        _ = futimens(output, [status.st_atim, status.st_mtim])
    }

    private func copyExtendedAttributes(of input: Int32, to output: Int32) {
        guard let list = Calls.listAttributes, let get = Calls.getAttribute, let set = Calls.setAttribute else { return }
        let length = list(input, nil, 0)
        guard length > 0 else { return }
        var names = [CChar](repeating: 0, count: length)
        let count = list(input, &names, length)
        guard count > 0 else { return }
        for name in names.prefix(count).split(separator: 0) {
            let name = Array(name) + [0]
            // What a program may do, and who may use it, is the system's to
            // say of a new file.
            guard strncmp(name, "security.", 9) != 0 else { continue }
            let size = get(input, name, nil, 0)
            guard size >= 0 else { continue }
            var value = [UInt8](repeating: 0, count: max(size, 1))
            let read = get(input, name, &value, size)
            guard read >= 0 else { continue }
            _ = set(output, name, value, read, 0)
        }
    }
}

#endif
