//
//  AppsView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import SettingsCore

/// The Apps pane: which app opens what, what's done about disks and cards
/// put in, and each app.
struct AppsView: View {

    let model: AppsModel

    let settings: SettingsModel

    /// The app whose own settings are shown.
    @State private var shown: Application?

    var body: some View {
        Form {
            defaultApps
            media
            apps
        }
        .navigationTitle("Apps")
        .task { await model.refresh() }
        .sheet(item: $shown) { app in
            AppView(app: app, model: model, settings: settings) { shown = nil }
        }
        .alert("Apps", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil && shown == nil }, set: { if !$0 { model.problem = nil } })
    }

    private var values: DesktopValues { settings.appearance.values }

    // MARK: Default apps

    private var defaultApps: some View {
        Section("Default Apps") {
            ForEach(DefaultAppKind.allCases) { kind in
                let choices = model.defaults?.apps(forExactly: kind.mainType) ?? []
                if choices.isEmpty {
                    LabeledContent(kind.title) {
                        Text("No App").foregroundStyle(Color.secondary)
                    }
                    .frame(minHeight: Metrics.minimumTarget)
                } else {
                    Picker(kind.title, selection: Binding(
                        get: { choices.first?.id ?? "" },
                        set: { model.choose($0, for: kind) }
                    )) {
                        // By name, so they stay where they are.
                        ForEach(choices.sorted { $0.name < $1.name }) { app in
                            Text(app.name).tag(app.id)
                        }
                    }
                    .frame(minHeight: Metrics.minimumTarget)
                    .accessibilityIdentifier("default-\(kind.rawValue)")
                }
            }
        }
    }

    // MARK: Disks and cards

    /// What can be done about a kind of media.
    private enum MediaChoice: Hashable {
        case ask, nothing, openFolder
        case app(String)
    }

    @ViewBuilder
    private var media: some View {
        if values.has(DesktopValues.mediaNamespace) {
            Section {
                Toggle("Open Disks as They're Put In", isOn: settings.binding(.mountsMedia, default: true))
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("media-mounts")
                Toggle("Ask What to Do with Them", isOn: Binding(
                    get: { values[.neverAsksAboutMedia] != true },
                    set: { settings.set(.neverAsksAboutMedia, to: !$0) }
                ))
                .disabled(!settings.canChange)
                .accessibilityIdentifier("media-asks")
                if values[.neverAsksAboutMedia] != true {
                    ForEach(MediaKind.allCases) { kind in
                        Picker(kind.title, selection: mediaChoice(kind)) {
                            Text("Ask").tag(MediaChoice.ask)
                            Text("Do Nothing").tag(MediaChoice.nothing)
                            Text("Open Folder").tag(MediaChoice.openFolder)
                            ForEach(model.defaults?.apps(forExactly: kind.type) ?? []) { app in
                                Text(app.name).tag(MediaChoice.app(app.id))
                            }
                        }
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("media-\(kind)")
                    }
                }
            } header: {
                Text("Removable Media")
            }
        }
    }

    private func mediaChoice(_ kind: MediaKind) -> Binding<MediaChoice> {
        Binding(
            get: {
                switch values.action(for: kind) {
                case .ask: .ask
                case .nothing: .nothing
                case .openFolder: .openFolder
                case .startApp: model.defaults?.app(for: kind.type).map { .app($0.id) } ?? .ask
                }
            },
            set: { choice in
                let action: MediaAction
                switch choice {
                case .ask: action = .ask
                case .nothing: action = .nothing
                case .openFolder: action = .openFolder
                case let .app(id):
                    action = .startApp
                    if let app = model.defaults?.app(id: id) { model.choose(app, for: [kind.type]) }
                }
                for (key, types) in values.lists(setting: action, for: kind) {
                    settings.set(key, to: types)
                }
            }
        )
    }

    // MARK: The apps

    private var apps: some View {
        Section("Apps") {
            ForEach(model.apps) { app in
                DetailRow(title: app.name) { shown = app }
                    .accessibilityIdentifier("app-\(app.id)")
            }
        }
    }
}

/// A row that opens more about what it names.
struct DetailRow: View {

    let title: String

    var detail: String?

    let open: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .foregroundStyle(Color.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
        }
        .frame(minHeight: Metrics.minimumTarget)
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }
}

/// One app: its notifications, what it's allowed, what it opens, and what
/// it takes up.
struct AppView: View {

    let app: Application

    let model: AppsModel

    let settings: SettingsModel

    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                notifications
                permissions
                files
                storage
            }
            .navigationTitle(app.name)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                }
            }
        }
        .task { await model.measure(app) }
        .alert(app.name, isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    @ViewBuilder
    private var notifications: some View {
        if settings.appearance.values.has(DesktopValues.appNotificationsNamespace) {
            Section("Notifications") {
                notificationRuleRows(app: app.id, settings: settings)
            }
        }
    }

    /// Only what it asked for: an app outside a sandbox isn't held to any.
    @ViewBuilder
    private var permissions: some View {
        let allowed = model.permissions[app.id] ?? [:]
        if !allowed.isEmpty {
            Section("Permissions") {
                ForEach(AppPermission.allCases.filter { allowed[$0] != nil }) { permission in
                    Toggle(permission.title, isOn: Binding(
                        get: { allowed[permission] ?? false },
                        set: { model.set(permission, for: app, to: $0) }
                    ))
                    .accessibilityIdentifier("permission-\(permission.rawValue)")
                }
            }
        }
    }

    @ViewBuilder
    private var files: some View {
        if !app.mimeTypes.isEmpty {
            Section {
                ForEach(app.mimeTypes, id: \.self) { type in
                    let isDefault = model.defaults?.app(for: type)?.id == app.id
                    let others = (model.defaults?.apps(for: type) ?? []).filter { $0.id != app.id }
                    Toggle(isOn: Binding(
                        get: { isDefault },
                        set: { model.choose($0 ? app : others.first, for: [type]) }
                    )) {
                        Text(Self.title(of: type))
                            .lineLimit(1)
                    }
                    // With no other app there's none to open them instead.
                    .disabled(isDefault && others.isEmpty)
                }
            } header: {
                Text("Opens")
            } footer: {
                Text("What's on opens with \(app.name).")
            }
        }
    }

    private static func title(of type: String) -> String {
        let scheme = "x-scheme-handler/"
        return type.hasPrefix(scheme) ? "\(type.dropFirst(scheme.count)): links" : type
    }

    @ViewBuilder
    private var storage: some View {
        if let storage = model.storage[app.id] {
            Section("Storage") {
                LabeledContent("App", value: ByteCount.format(storage.app))
                LabeledContent("Data", value: ByteCount.format(storage.data))
                LabeledContent("Cache", value: ByteCount.format(storage.cache))
                if storage.cache > 0 {
                    Button("Clear Cache") { model.clearCache(of: app) }
                }
            }
        }
    }
}

#endif
