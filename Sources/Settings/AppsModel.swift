//
//  AppsModel.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import FilesCore
import Foundation
import Observation
import SettingsCore

/// The installed apps, what each opens, what the portals let it do, and
/// what it takes up.
@Observable
final class AppsModel {

    private(set) var defaults: DefaultApps?

    private(set) var permissions: AppPermissions = [:]

    /// The sizes measured so far, by app.
    private(set) var storage: [String: AppDiskUse] = [:]

    var problem: String?

    @ObservationIgnored private var store: PermissionStore?

    /// The apps lists have, by name.
    private(set) var apps: [Application] = []

    /// Reads the apps and their permissions, each time the pane is shown:
    /// apps come and go.
    func refresh() async {
        await readApps()
        if store == nil {
            store = try? await PermissionStore.connect()
        }
        if let store {
            permissions = await store.read()
        }
    }

    private func readApps() async {
        let (defaults, apps) = await Task.detached(priority: .userInitiated) {
            let defaults = DefaultApps.current()
            let shown = defaults.apps.filter { $0.isShown() }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return (defaults, shown)
        }.value
        self.defaults = defaults
        self.apps = apps
    }

    /// What an app goes by, or the name it gave where it has no entry.
    func name(of id: String) -> String {
        defaults?.app(id: id)?.name ?? id
    }

    // MARK: What opens what

    func choose(_ app: Application?, for types: [String]) {
        do {
            try DefaultApps.choose(app, for: types)
        } catch {
            problem = "The choice couldn't be kept: \(error.localizedDescription)"
        }
        Task { await readApps() }
    }

    func choose(_ id: String, for kind: DefaultAppKind) {
        guard let app = defaults?.app(id: id) else { return }
        choose(app, for: kind.types(for: app))
    }

    // MARK: Permissions

    func set(_ permission: AppPermission, for app: Application, to isAllowed: Bool) {
        guard let store else { return }
        let old = permissions[app.id]?[permission]
        permissions[app.id, default: [:]][permission] = isAllowed
        Task {
            do {
                try await store.set(permission, for: app.id, to: isAllowed)
            } catch {
                permissions[app.id]?[permission] = old
                problem = "The permission couldn't be changed: \(error)"
            }
        }
    }

    // MARK: Storage

    func measure(_ app: Application) async {
        storage[app.id] = await Task.detached(priority: .utility) { AppDiskUse.measure(app) }.value
    }

    func clearCache(of app: Application) {
        Task {
            do {
                try await Task.detached { try AppDiskUse.clearCache(of: app) }.value
            } catch {
                problem = "The cache couldn't be cleared: \(error.localizedDescription)"
            }
            await measure(app)
        }
    }
}

#endif
