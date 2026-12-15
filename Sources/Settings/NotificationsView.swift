//
//  NotificationsView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import SettingsCore

/// The Notifications pane: whether any are shown, and each app's, for the
/// apps that have sent one.
struct NotificationsView: View {

    let model: AppsModel

    let settings: SettingsModel

    @State private var shown: NotifyingApp?

    private struct NotifyingApp: Identifiable {
        let id: String
        let name: String
    }

    private var values: DesktopValues { settings.appearance.values }

    private var apps: [NotifyingApp] {
        (values[.notifyingApps] ?? [])
            .map { NotifyingApp(id: $0, name: model.name(of: $0)) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    var body: some View {
        Form {
            if values.has(DesktopValues.notificationsNamespace) {
                general
                list
            } else {
                Section {
                    Text(settings.note ?? "The desktop doesn't keep settings for notifications.")
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .navigationTitle("Notifications")
        .task { await model.refresh() }
        .sheet(item: $shown) { app in
            NavigationStack {
                Form {
                    Section {
                        notificationRuleRows(app: app.id, settings: settings)
                    }
                }
                .navigationTitle(app.name)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { shown = nil }
                    }
                }
            }
        }
    }

    private var general: some View {
        Section {
            Toggle("Do Not Disturb", isOn: Binding(
                get: { values[.showsBanners] == false },
                set: { settings.set(.showsBanners, to: !$0) }
            ))
            .disabled(!settings.canChange)
            .accessibilityIdentifier("do-not-disturb")
            Toggle("On the Lock Screen", isOn: settings.binding(.notifiesOnLockScreen, default: true))
                .disabled(!settings.canChange)
                .accessibilityIdentifier("notifications-lock-screen")
        } footer: {
            Text("With Do Not Disturb they make no sound and go to the list under the bell. What's critical is still shown.")
        }
    }

    private var list: some View {
        Section("Apps") {
            if apps.isEmpty {
                Text("No app has sent one yet.")
                    .foregroundStyle(Color.secondary)
            }
            ForEach(apps) { app in
                DetailRow(title: app.name, detail: values.isOn(.shows, for: app.id) ? "On" : "Off") { shown = app }
                    .accessibilityIdentifier("notifying-\(app.id)")
            }
        }
    }
}

/// What one app's notifications do. Not a view of its own, which a form
/// would take for one row.
func notificationRuleRows(app: String, settings: SettingsModel) -> some View {
    let values = settings.appearance.values
    return ForEach(AppNotificationRule.allCases) { rule in
        Toggle(rule.title, isOn: Binding(
            get: { values.isOn(rule, for: app) },
            set: { settings.set(rule.key, to: values.apps(rule, setting: $0, for: app)) }
        ))
        .disabled(!settings.canChange || !values.isInEffect(rule, for: app))
        .accessibilityIdentifier("rule-\(rule.rawValue)")
    }
}

#endif
