//
//  ShortcutsView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Observation
import SettingsCore

/// Choosing a shortcut's keys by pressing them, and what happens to
/// whatever had them.
@Observable
final class ShortcutsModel {

    let settings: SettingsModel

    /// What keys are waited for.
    private(set) var recording: ShortcutOwner?

    /// Keys that something else has, until the user says what to do.
    var conflict: Conflict?

    var problem: String?

    struct Conflict {
        let keys: ShortcutKeys
        let owner: ShortcutOwner
        let wanted: ShortcutOwner
    }

    init(settings: SettingsModel) {
        self.settings = settings
    }

    private var input: DesktopValues { settings.appearance.values }

    var custom: [CustomShortcut] { input[.customShortcuts] ?? [] }

    func record(for owner: ShortcutOwner) {
        guard recording == nil else { return }
        recording = owner
        Task {
            defer { recording = nil }
            do {
                guard let keys = try await ShortcutRecorder.record() else { return }
                if let current = input.owner(of: keys), current != owner {
                    conflict = Conflict(keys: keys, owner: current, wanted: owner)
                } else {
                    give(keys, to: owner)
                }
            } catch {
                problem = "The keys couldn't be read: \(error)"
            }
        }
    }

    /// Takes the keys from what has them for what wants them.
    func settleConflict() {
        guard let conflict else { return }
        self.conflict = nil
        give(nil, to: conflict.owner)
        give(conflict.keys, to: conflict.wanted)
    }

    /// Gives something keys, or none.
    func give(_ keys: ShortcutKeys?, to owner: ShortcutOwner) {
        switch owner {
        case let .action(action):
            settings.set(.shortcut(action), to: keys.map { [$0] } ?? [])
        case let .custom(index, _):
            var list = custom
            guard list.indices.contains(index) else { return }
            list[index].keys = keys ?? ShortcutKeys("")
            settings.set(.customShortcuts, to: list)
        }
    }

    /// Goes back to the desktop's own keys for everything it does.
    func resetActions() {
        for action in ShortcutAction.allCases {
            settings.set(.shortcut(action), to: .desktopsOwn)
        }
    }

    func add(name: String, command: String) {
        settings.set(.customShortcuts, to: custom + [CustomShortcut(name: name, command: command, keys: ShortcutKeys(""))])
    }

    func remove(at index: Int) {
        var list = custom
        guard list.indices.contains(index) else { return }
        list.remove(at: index)
        settings.set(.customShortcuts, to: list)
    }
}

/// Every shortcut of the desktop's, with its keys to change, and the
/// user's own.
struct ShortcutsView: View {

    @State private var model: ShortcutsModel

    let done: () -> Void

    @State private var name = ""

    @State private var command = ""

    init(settings: SettingsModel, done: @escaping () -> Void) {
        _model = State(initialValue: ShortcutsModel(settings: settings))
        self.done = done
    }

    var body: some View {
        let input = model.settings.appearance.values
        NavigationStack {
            Form {
                ForEach(ShortcutAction.groups, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.actions) { action in
                            row(action.title, keys: input[.shortcut(action)]?.first, owner: .action(action))
                        }
                    }
                }
                Section {
                    ForEach(Array(model.custom.enumerated()), id: \.offset) { index, shortcut in
                        HStack(spacing: 8) {
                            row(shortcut.name, detail: shortcut.command, keys: shortcut.keys, owner: .custom(index, name: shortcut.name))
                            Button { model.remove(at: index) } label: {
                                Image(systemName: "trash")
                            }
                            .accessibilityLabel("Delete \(shortcut.name)")
                        }
                    }
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("custom-name")
                    TextField("Command", text: $command)
                        .accessibilityIdentifier("custom-command")
                    Button("Add") {
                        model.add(name: name.isEmpty ? command : name, command: command)
                        name = ""
                        command = ""
                    }
                    .disabled(command.isEmpty)
                    .accessibilityIdentifier("custom-add")
                } header: {
                    Text("Your Own")
                } footer: {
                    Text("Each runs a command.")
                }
                Section {
                    Button("Use the Desktop's Own Keys") { model.resetActions() }
                        .accessibilityIdentifier("shortcuts-reset")
                }
            }
            .disabled(!model.settings.canChange)
            .navigationTitle("Keyboard Shortcuts")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                }
            }
        }
        .alert("Already in Use", isPresented: Binding(get: { model.conflict != nil }, set: { if !$0 { model.conflict = nil } })) {
            Button("Reassign") { model.settleConflict() }
            Button("Cancel", role: .cancel) { model.conflict = nil }
        } message: {
            Text(model.conflict.map { "\($0.keys.title) is for \($0.owner.title), which will have no keys." } ?? "")
        }
        .alert("Keyboard Shortcuts", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private func row(_ title: String, detail: String? = nil, keys: ShortcutKeys?, owner: ShortcutOwner) -> some View {
        let keys = keys.flatMap { $0.setting.isEmpty ? nil : $0 }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button(model.recording == owner ? "Press Keys…" : keys?.title ?? "None") { model.record(for: owner) }
                .accessibilityIdentifier("keys-\(title)")
            if keys != nil {
                Button { model.give(nil, to: owner) } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("Remove \(title)'s Keys")
            }
        }
        .frame(minHeight: Metrics.minimumTarget)
    }
}

#endif
