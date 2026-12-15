//
//  MultitaskingView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import SettingsCore

/// How windows, the dock and spaces work.
struct MultitaskingView: View {

    let settings: SettingsModel

    var body: some View {
        let values = settings.appearance.values
        Form {
            if let note = settings.note ?? missing {
                Section {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            Section {
                Toggle("Hot Corner", isOn: settings.binding(.hasHotCorner, default: false))
                    .frame(minHeight: Metrics.minimumTarget)
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("hot-corner")
                Toggle("Tile Windows at the Edges", isOn: settings.binding(.tilesAtEdges, default: true))
                    .frame(minHeight: Metrics.minimumTarget)
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("edge-tiling")
            } header: {
                Text("Windows")
            } footer: {
                Text("The pointer in the top left corner shows every window. A window dragged to the left or right edge of the screen fills that half of it, and to the top all of it.")
            }
            if values.has(DesktopValues.dockNamespace) {
                Section {
                    Toggle("Hide the Dock", isOn: settings.binding(.hidesDock, default: false))
                        .frame(minHeight: Metrics.minimumTarget)
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("dock-autohide")
                } header: {
                    Text("Dock")
                } footer: {
                    Text("It shows when the pointer is at the bottom of the screen, and windows have its room.")
                }
            }
            Section {
                Picker("Spaces", selection: spaces) {
                    Text("As They're Used").tag(Int32(0))
                    ForEach(SpaceCount.choices(current: values[.spaceCount] ?? 4), id: \.self) { count in
                        Text("\(count)").tag(count)
                    }
                }
                .frame(minHeight: Metrics.minimumTarget)
                .disabled(!settings.canChange)
                .accessibilityIdentifier("space-count")
                Picker("Command-Tab Has", selection: settings.binding(.switchesWithinSpace, default: false)) {
                    Text("Apps on Every Space").tag(false)
                    Text("Apps on This Space").tag(true)
                }
                .frame(minHeight: Metrics.minimumTarget)
                .disabled(!settings.canChange)
                .accessibilityIdentifier("switcher-scope")
            } header: {
                Text("Spaces")
            } footer: {
                Text("Control and a number shows a space. As they're used, there's always an empty one after the last.")
            }
        }
        .navigationTitle("Multitasking")
    }

    /// What's said on a desktop from before it had these.
    private var missing: String? {
        guard case .connected = settings.connection, !settings.appearance.values.has(DesktopValues.windowsNamespace) else { return nil }
        return "The desktop doesn't have these settings."
    }

    /// The number of spaces, or 0 for as they're used.
    private var spaces: Binding<Int32> {
        Binding(
            get: {
                let values = settings.appearance.values
                return values[.spacesAreDynamic] == true ? 0 : values[.spaceCount] ?? 4
            },
            set: { count in
                if count > 0 {
                    settings.set(.spaceCount, to: count)
                }
                settings.set(.spacesAreDynamic, to: count == 0)
            }
        )
    }
}

#endif
