//
//  FontBookModel.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import FontBookCore
import Foundation
import Observation

/// Which of the fonts are listed.
enum FontScope: String, CaseIterable, Identifiable {

    case all
    case user
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .user: "My Fonts"
        case .system: "System"
        }
    }

    func includes(_ face: FontFace) -> Bool {
        switch self {
        case .all: true
        case .user: face.location == .user
        case .system: face.location == .system
        }
    }
}

/// Font files opened to be looked at, and perhaps installed.
struct OpenedFonts: Identifiable {

    let id = UUID()

    var files: [URL]

    var families: [FontFamily]

    /// Installed faces the files' have the names of.
    var duplicates: [FontFace]

    /// Whether every file is already one of the user's.
    var isInstalled: Bool

    var title: String {
        families.count == 1 ? families[0].name : "\(families.count) Families"
    }
}

/// The fonts of the computer, kept in step as they're installed and
/// removed, and what's done with them.
@Observable
final class FontBookModel {

    /// Every family, before searching.
    private(set) var allFamilies: [FontFamily] = []

    /// The families listed, with the faces found in each.
    private(set) var families: [FontFamily] = []

    private(set) var isLoading = true

    /// Whether an install or a removal is under way.
    private(set) var isWorking = false

    var scope = FontScope.all {
        didSet { if scope != oldValue { search() } }
    }

    /// What the families listed look like.
    var filter = FontFilter() {
        didSet { if filter != oldValue { search() } }
    }

    var query = "" {
        didSet { if query != oldValue { search() } }
    }

    /// The files opened and not yet installed or closed.
    var opened: OpenedFonts?

    /// Why the last thing asked for didn't happen.
    var problem: String?

    @ObservationIgnored private let library: (any FontLibrary)?

    @ObservationIgnored private var hasStarted = false

    init(library: (any FontLibrary)? = systemFontLibrary()) {
        self.library = library
    }

    /// Whether there are fonts to know of: there's no library on iOS.
    var isAvailable: Bool { library != nil }

    // MARK: Listing

    /// Reads the fonts, opens the files there are to open, and follows the
    /// fonts from then on. Once.
    func start(opening files: [URL] = []) async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let library else {
            isLoading = false
            return
        }
        // Heard from before reading, so nothing between the two is missed.
        let changes = library.changes()
        await reload()
        isLoading = false
        if !files.isEmpty { await open(files) }
        for await _ in changes {
            await reload()
        }
    }

    private func reload() async {
        guard let library else { return }
        allFamilies = await Task.detached(priority: .userInitiated) {
            FontFamily.families(of: library.faces())
        }.value
        search()
    }

    /// Works out what's listed.
    private func search() {
        let scoped = scope == .all ? allFamilies : allFamilies.compactMap { family in
            let faces = family.faces.filter(scope.includes)
            return faces.isEmpty ? nil : FontFamily(name: family.name, faces: faces)
        }
        // Before searching, which leaves out faces a family is known by.
        let filtered = filter.filter(scoped)
        families = FontSearch(query, among: filtered.flatMap(\.faces)).filter(filtered)
    }

    /// A family with all its faces, whatever is searched for.
    func family(named name: String) -> FontFamily? {
        allFamilies.first { $0.name == name }
    }

    // MARK: Installing

    /// Opens font files to be looked at. Where some aren't fonts it says so,
    /// and opens the others.
    func open(_ files: [URL]) async {
        guard let library else { return }
        let installed = allFamilies.flatMap(\.faces)
        let (opened, rejected) = await Task.detached(priority: .userInitiated) {
            var faces: [FontFace] = []
            var readable: [URL] = []
            var rejected: [String] = []
            for file in files {
                let found = library.faces(in: file)
                if found.isEmpty {
                    rejected.append(file.lastPathComponent)
                } else {
                    readable.append(file)
                    faces += found
                }
            }
            let opened = faces.isEmpty ? nil : OpenedFonts(
                files: readable,
                families: FontFamily.families(of: faces),
                duplicates: library.duplicates(of: faces, among: installed),
                isInstalled: readable.allSatisfy(library.userFonts.contains)
            )
            return (opened, rejected)
        }.value
        self.opened = opened
        if let first = rejected.first {
            problem = rejected.count == 1
                ? FontLibraryError.notAFont(first).localizedDescription
                : "\(rejected.count) of the files aren't fonts that can be read."
        }
    }

    /// Installs opened files for the user, and closes them.
    func install(_ files: [URL]) async {
        guard let library else { return }
        if await perform({ _ = try library.install(files) }) {
            opened = nil
        }
    }

    /// The user's own files that a family's faces are in.
    func removableFiles(of family: FontFamily) -> [URL] {
        Set(family.faces.filter { $0.location == .user }.map(\.file)).sorted { $0.path < $1.path }
    }

    /// Moves font files of the user's to the trash.
    func remove(_ files: [URL]) async {
        guard let library else { return }
        await perform {
            for file in files { _ = try library.remove(file) }
        }
    }

    /// Changes the fonts, and lists them again however it went.
    @discardableResult
    private func perform(_ change: @escaping @Sendable () throws -> Void) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        let failure = await Task.detached(priority: .userInitiated) { () -> String? in
            do {
                try change()
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        await reload()
        if let failure { problem = failure }
        return failure == nil
    }
}

#endif
