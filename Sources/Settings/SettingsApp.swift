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

    @State private var models = PaneModels()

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
                                PaneView(pane: pane, models: models)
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
            PaneView(pane: .appearance, models: models)
        }
        .task {
            await models.settings.start()
        }
        .alert("Couldn't Change That", isPresented: problemIsShown) {
            Button("OK") { models.settings.problem = nil }
        } message: {
            Text(models.settings.problem ?? "")
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { models.settings.problem != nil }, set: { if !$0 { models.settings.problem = nil } })
    }
}

/// What each pane knows, kept while another one is shown.
@MainActor
final class PaneModels {

    let settings = SettingsModel()

    let wifi = WiFiModel()

    let bluetooth = BluetoothModel()

    let displays = DisplaysModel()

    let pointers = PointersModel()

    let sound = SoundModel()

    let power = PowerModel()

    let apps = AppsModel()

    let network = NetworkModel()

    let clock = ClockModel()

    let language = LanguageModel()

    let users = UsersModel()

    let secureShell = SecureShellModel()

    let about = AboutModel()
}

/// A pane.
struct PaneView: View {

    let pane: SettingsPane

    let models: PaneModels

    private var settings: SettingsModel { models.settings }

    var body: some View {
        switch pane {
        case .wifi:
            WiFiView(model: models.wifi, network: models.network)
        case .network:
            NetworkView(model: models.network, settings: settings)
        case .bluetooth:
            BluetoothView(model: models.bluetooth)
        case .displays:
            DisplaysView(model: models.displays, settings: settings)
        case .mouse:
            MouseView(model: models.pointers, settings: settings)
        case .keyboard:
            KeyboardView(settings: settings)
        case .sound:
            SoundView(model: models.sound, settings: settings)
        case .power:
            PowerView(model: models.power, settings: settings)
        case .multitasking:
            MultitaskingView(settings: settings)
        case .appearance:
            AppearanceView(model: settings)
        case .clock:
            ClockView(model: models.clock, settings: settings)
        case .language:
            LanguageView(model: models.language, settings: settings)
        case .users:
            UsersView(model: models.users)
        case .secureShell:
            SecureShellView(model: models.secureShell)
        case .about:
            AboutView(model: models.about)
        case .notifications:
            NotificationsView(model: models.apps, settings: settings)
        case .apps:
            AppsView(model: models.apps, settings: settings)
        }
    }
}

#endif
