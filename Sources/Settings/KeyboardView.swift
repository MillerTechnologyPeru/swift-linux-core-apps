//
//  KeyboardView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import SettingsCore

/// Keyboard: the layouts typed in, the keys for characters no key has,
/// and how held keys repeat.
struct KeyboardView: View {

    let settings: SettingsModel

    @State private var catalog = KeyboardLayoutCatalog()

    @State private var isAdding = false

    @State private var showsShortcuts = false

    /// Typed to try the settings, and kept nowhere.
    @State private var trial = ""

    var body: some View {
        Group {
            if settings.appearance.values.has(DesktopValues.keyboardNamespace) {
                form
            } else {
                EmptyState("Not Available", message: settings.note ?? "This desktop doesn't have settings for the keyboard.")
            }
        }
        .navigationTitle("Keyboard")
        .task {
            catalog = await Task.detached(priority: .utility) { KeyboardLayoutCatalog.installed() }.value
        }
        .sheet(isPresented: $showsShortcuts) {
            ShortcutsView(settings: settings) { showsShortcuts = false }
        }
        .sheet(isPresented: $isAdding) {
            LayoutPicker(catalog: catalog, chosen: Set(sources.map(\.name))) { layout in
                isAdding = false
                if let layout {
                    settings.set(.inputSources, to: sources + [layout.source])
                }
            }
        }
    }

    private var form: some View {
        Form {
            if let note = settings.note {
                Section {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            layouts
            if settings.appearance.values.has(DesktopValues.shortcutsNamespace) {
                Section {
                    Button("Keyboard Shortcuts…") { showsShortcuts = true }
                        .accessibilityIdentifier("shortcuts")
                }
            }
            Section {
                keyPicker("Compose Key", group: "compose", choices: KeyChoice.compose)
                keyPicker("Alternate Characters", group: "lv3", choices: KeyChoice.alternateCharacters)
            } header: {
                Text("Special Characters")
            } footer: {
                Text("Press the compose key and then two others for a character made of both: ' and e make é. Hold the alternate characters key for a key's other characters.")
            }
            Section("Key Repeat") {
                Toggle("Repeat Held Keys", isOn: settings.binding(.keyRepeat, default: true))
                    .accessibilityIdentifier("key-repeat")
                if settings.appearance.values[.keyRepeat] ?? true {
                    SettingSlider(title: "Delay", value: delay, range: 150 ... 1000, low: "Short", high: "Long")
                        .accessibilityIdentifier("key-repeat-delay")
                    SettingSlider(title: "Speed", value: rate, range: 5 ... 60, low: "Slow", high: "Fast")
                        .accessibilityIdentifier("key-repeat-speed")
                }
                TextField("Type here to try it", text: $trial)
                    .accessibilityIdentifier("keyboard-trial")
            }
        }
        .disabled(!settings.canChange)
    }

    // MARK: Layouts

    /// The layouts chosen, or the session's when none are.
    private var sources: [InputSource] {
        let chosen = settings.appearance.values[.inputSources] ?? []
        return chosen.isEmpty ? KeyboardLayoutCatalog.sessionSources() : chosen
    }

    private var layouts: some View {
        Section {
            ForEach(Array(sources.enumerated()), id: \.element) { index, source in
                HStack(spacing: 12) {
                    Text(catalog.title(of: source))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if index > 0 {
                        Button { moveUp(index) } label: {
                            Image(systemName: "chevron.up")
                        }
                        .accessibilityLabel("Move Up")
                        .accessibilityIdentifier("layout-up-\(source.name)")
                    }
                    if sources.count > 1 {
                        Button { remove(source) } label: {
                            Image(systemName: "minus.circle")
                        }
                        .accessibilityLabel("Remove")
                        .accessibilityIdentifier("layout-remove-\(source.name)")
                    }
                }
                .frame(minHeight: Metrics.minimumTarget)
            }
            Button("Add a Layout…") { isAdding = true }
                .disabled(sources.count >= KeyboardLayoutCatalog.limit || catalog.layouts.isEmpty)
                .accessibilityIdentifier("layout-add")
            if sources.count > 1, settings.appearance.values[.layoutPerWindow] != nil {
                Toggle("A Layout for Each Window", isOn: settings.binding(.layoutPerWindow, default: false))
                    .accessibilityIdentifier("layout-per-window")
            }
        } header: {
            Text("Layouts")
        } footer: {
            Text(sources.count < KeyboardLayoutCatalog.limit
                ? "The first is typed in at login."
                : "A keyboard can have no more than \(KeyboardLayoutCatalog.limit) layouts.")
        }
    }

    private func moveUp(_ index: Int) {
        var sources = self.sources
        guard sources.indices.contains(index), index > 0 else { return }
        sources.swapAt(index, index - 1)
        settings.set(.inputSources, to: sources)
    }

    private func remove(_ source: InputSource) {
        settings.set(.inputSources, to: sources.filter { $0 != source })
    }

    // MARK: Keys

    private func keyPicker(_ title: String, group: String, choices: [KeyChoice]) -> some View {
        let options = settings.appearance.values[.keyboardOptions] ?? XKBOptions()
        let current = options[group: group] ?? ""
        // One chosen elsewhere is shown by its own name.
        let choices = choices.contains { $0.id == current } ? choices : choices + [KeyChoice(id: current, title: current)]
        return Picker(title, selection: Binding(
            get: { settings.appearance.values[.keyboardOptions]?[group: group] ?? "" },
            set: { choice in
                var options = settings.appearance.values[.keyboardOptions] ?? XKBOptions()
                options[group: group] = choice.isEmpty ? nil : choice
                settings.set(.keyboardOptions, to: options)
            }
        )) {
            ForEach(choices) { choice in
                Text(choice.title).tag(choice.id)
            }
        }
        .accessibilityIdentifier("key-\(group)")
    }

    private var delay: Binding<Double> {
        Binding(
            get: { Double(settings.appearance.values[.keyRepeatDelay] ?? 600) },
            set: { settings.set(.keyRepeatDelay, to: UInt32($0.rounded())) }
        )
    }

    /// Keys a second, which the setting has as the milliseconds between
    /// them.
    private var rate: Binding<Double> {
        Binding(
            get: { 1000 / Double(max(settings.appearance.values[.keyRepeatInterval] ?? 40, 1)) },
            set: { settings.set(.keyRepeatInterval, to: UInt32((1000 / $0).rounded())) }
        )
    }
}

/// Picks a layout to add, from every one XKB has.
private struct LayoutPicker: View {

    let catalog: KeyboardLayoutCatalog

    /// Those chosen already, which aren't offered again.
    let chosen: Set<String>

    /// Called with the layout, or `nil` if none was picked.
    let done: (KeyboardLayoutCatalog.Layout?) -> Void

    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(catalog.matching(query).filter { !chosen.contains($0.id) }.prefix(300)) { layout in
                    Button {
                        done(layout)
                    } label: {
                        Text(layout.title)
                            .foregroundStyle(Color.primary)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: Metrics.minimumTarget - 8, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .plainButton()
                    .accessibilityIdentifier("layout-\(layout.id)")
                }
            }
            .searchable(text: $query, prompt: Text("Search layouts"))
            .navigationTitle("Add a Layout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { done(nil) }
                }
            }
        }
    }
}

#endif
