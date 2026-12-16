//
//  ConflictView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation

/// Asks what to do about items whose names are taken where they're going,
/// one after the other or about all at once.
struct ConflictView: View {

    @EnvironmentObject private var model: FilesModel

    @State private var isForAll = false

    /// When the last item was answered about.
    @State private var answered: Date?

    var body: some View {
        NavigationStack {
            Group {
                if let pending = model.pending, let item = pending.conflicts.first {
                    question(pending, item)
                }
            }
            .navigationTitle("Name Taken")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.pending = nil }
                }
            }
        }
    }

    private func question(_ pending: PendingTransfer, _ item: URL) -> some View {
        let others = pending.conflicts.count - 1
        let existing = pending.existing(for: item)
        let isFolder = isFolder(existing)
        return Form {
            Section {
                row("There now", existing)
                row(pending.isMove ? "Being moved there" : "Being copied there", item)
                // It stays for the last one, for the buttons to stay where
                // they were.
                if others > 0 || !pending.choices.isEmpty {
                    Toggle(Self.forAll(others), isOn: $isForAll)
                        .disabled(others == 0)
                }
            } header: {
                Text("“\(item.lastPathComponent)” is already in “\(pending.folder.lastPathComponent)”.")
            }
            Section {
                Button("Keep Both") { answer(.keepBoth, item) }
                Button("Skip") { answer(.skip, item) }
                Button("Replace", role: .destructive) { answer(.replace, item) }
            } footer: {
                Text(isFolder
                    ? "Replacing deletes the folder that's there now, with all it holds, for good."
                    : "Replacing deletes the one that's there now for good.")
            }
        }
    }

    private static func forAll(_ others: Int) -> String {
        switch others {
        case 0: "This is the last one"
        case 1: "Do the same for the other one"
        default: "Do the same for the other \(others)"
        }
    }

    /// Takes an answer. The second click of a double click isn't one about
    /// the next item, which is asked about in the same place.
    private func answer(_ policy: ConflictPolicy, _ item: URL) {
        if let answered, Date().timeIntervalSince(answered) < 0.5 { return }
        answered = Date()
        model.answer(policy, about: item, forAll: isForAll)
    }

    private func row(_ title: String, _ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(details(of: url))
                .font(.caption)
                .foregroundStyle(Color.secondary)
        }
    }

    /// What tells one from the other: its size, and when it was changed.
    private func details(of url: URL) -> String {
        guard let properties = try? FileProperties.load(url) else { return "" }
        return [
            isFolder(url) ? "Folder" : properties.size.map(ByteCount.format),
            properties.modified?.formatted(date: .abbreviated, time: .shortened),
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

#endif
