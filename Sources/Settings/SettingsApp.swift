//
//  SettingsApp.swift
//  CoreApps
//

// Settings talks to the desktop's services over D-Bus, which a guest
// can't: it is a program only, on Cacao or on Apple's SwiftUI.
#if Native || Apple

import AppUI
import CoreAppsUI
import SettingsCore

/// The system's settings.
public struct SettingsApp: App {

    public init() { }

    public var body: some Scene {
        #if Native || (Apple && os(macOS))
        // On a desktop the window opens at a phone's size.
        WindowGroup("Settings") {
            SettingsView()
        }
        .defaultSize(width: Metrics.phoneSize.width, height: Metrics.phoneSize.height)
        #else
        WindowGroup {
            SettingsView()
        }
        #endif
    }
}

/// The panes in a sidebar, and the one picked beside it; one over the
/// other at a phone's width.
struct SettingsView: View {

    @State private var model = SettingsModel()

    @State private var wifi = WiFiModel()

    @State private var bluetooth = BluetoothModel()

    @State private var displays = DisplaysModel()

    @State private var pointers = PointersModel()

    @State private var sound = SoundModel()

    @State private var power = PowerModel()

    @State private var about = AboutModel()

    @State private var query = ""

    var body: some View {
        NavigationSplitView {
            List {
                // A row, as the sidebar's title bar has no room for a field.
                TextField("Search", text: $query)
                    .frame(minHeight: Metrics.minimumTarget)
                    .accessibilityIdentifier("pane-search")
                ForEach(SettingsPane.groups(matching: query), id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.panes) { pane in
                            NavigationLink {
                                PaneView(pane: pane, model: model, wifi: wifi, bluetooth: bluetooth, displays: displays, pointers: pointers, sound: sound, power: power, about: about)
                            } label: {
                                Label(pane.title, systemImage: pane.symbolName)
                                    .frame(minHeight: Metrics.minimumTarget)
                            }
                            .accessibilityIdentifier("pane-\(pane.rawValue)")
                        }
                    }
                }
            }
            .navigationTitle("Settings")
        } detail: {
            PaneView(pane: .appearance, model: model, wifi: wifi, bluetooth: bluetooth, displays: displays, pointers: pointers, sound: sound, power: power, about: about)
        }
        .task {
            await model.start()
        }
        .alert("Couldn't Change That", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// A pane, or what it will be.
struct PaneView: View {

    let pane: SettingsPane

    let model: SettingsModel

    let wifi: WiFiModel

    let bluetooth: BluetoothModel

    let displays: DisplaysModel

    let pointers: PointersModel

    let sound: SoundModel

    let power: PowerModel

    let about: AboutModel

    var body: some View {
        switch pane {
        case .wifi:
            WiFiView(model: wifi)
        case .bluetooth:
            BluetoothView(model: bluetooth)
        case .displays:
            DisplaysView(model: displays)
        case .mouse:
            MouseView(model: pointers, settings: model)
        case .keyboard:
            KeyboardView(settings: model)
        case .sound:
            SoundView(model: sound, settings: model)
        case .power:
            PowerView(model: power, settings: model)
        case .appearance:
            AppearanceView(model: model)
        case .about:
            AboutView(model: about)
        case .defaultApps:
            EmptyState(
                "Not Here Yet",
                message: pane.plannedService.map { "\(pane.title) will come with \($0)." }
            )
            .navigationTitle(pane.title)
        }
    }
}

#endif
