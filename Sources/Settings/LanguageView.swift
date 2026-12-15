//
//  LanguageView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import Observation
import SettingsCore

/// The locales there are, and the system's own.
@Observable
final class LanguageModel {

    private(set) var locales: [SystemLocale] = []

    /// The system's language, or `nil` where it can't be changed.
    private(set) var systemLanguage: SystemLocale?

    var problem: String?

    @ObservationIgnored private var client: SystemLocaleClient?

    @ObservationIgnored private var hasStarted = false

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        locales = await Task.detached(priority: .utility) { SystemLocales.installed() }.value
        client = try? await SystemLocaleClient.connect()
        await refresh()
    }

    private func refresh() async {
        guard let client, let variables = await client.read() else { return }
        systemLanguage = SystemLocale(id: SystemLocaleClient.language(in: variables) ?? "")
    }

    func setSystemLanguage(_ locale: SystemLocale) {
        guard let client else { return }
        systemLanguage = locale
        Task {
            do {
                try await client.setLanguage(locale.id)
            } catch SystemChangeFailure.cancelled {
            } catch {
                problem = "\(error)"
            }
            await refresh()
        }
    }
}

/// Language & Region: the language apps are in, the formats of dates and
/// numbers, and the login screen's language.
struct LanguageView: View {

    let model: LanguageModel

    let settings: SettingsModel

    private enum Sheet: String, Identifiable {
        case language
        case region
        case system
        var id: String { rawValue }
    }

    @State private var sheet: Sheet?

    var body: some View {
        let values = settings.appearance.values
        Form {
            if !values.has(DesktopValues.languageNamespace) || model.locales.isEmpty {
                Section {
                    Text(settings.note ?? (model.locales.isEmpty ? "This system has no languages to choose from." : "This desktop doesn't have settings for the language."))
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            } else {
                Section {
                    ChoiceRow(title: "Language", value: title(language)) { sheet = .language }
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("language")
                    ChoiceRow(title: "Formats", value: title(region)) { sheet = .region }
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("region")
                } footer: {
                    Text("Apps are in another language, and use another region's formats, the next time you log in. An app that isn't translated stays in its own.")
                }
                if let region {
                    example(of: region)
                }
            }
            if let system = model.systemLanguage, !model.locales.isEmpty {
                Section {
                    ChoiceRow(title: "Login Screen", value: title(system)) { sheet = .system }
                        .accessibilityIdentifier("system-language")
                } footer: {
                    Text("It's also the language of people who haven't chosen one.")
                }
            }
        }
        .navigationTitle("Language & Region")
        .task { await model.start() }
        .sheet(item: $sheet) { sheet in
            ChoiceList(
                title: sheet == .region ? "Formats" : "Language",
                items: { query in model.locales.filter { $0.matches(query) } },
                name: { $0.title },
                detail: { $0.title == $0.englishTitle ? "" : $0.englishTitle }
            ) { locale in
                self.sheet = nil
                guard let locale else { return }
                switch sheet {
                case .language: settings.set(.language, to: locale.id)
                case .region: settings.set(.region, to: locale.id)
                case .system: model.setSystemLanguage(locale)
                }
            }
        }
        .alert("Couldn't Change That", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private func example(of region: SystemLocale) -> some View {
        let example = region.example(Date())
        return Section("Example") {
            InfoRow(title: "Date", value: example.date)
            InfoRow(title: "Time", value: example.time)
            InfoRow(title: "Amount", value: example.number)
        }
    }

    /// The language chosen, or the session's.
    private var language: SystemLocale? {
        chosen(.language) ?? session(["LC_ALL", "LC_MESSAGES", "LANG"])
    }

    private var region: SystemLocale? {
        chosen(.region) ?? chosen(.language) ?? session(["LC_ALL", "LC_TIME", "LANG"])
    }

    private func chosen(_ key: DesktopKey<String>) -> SystemLocale? {
        settings.appearance.values[key].flatMap { $0.isEmpty ? nil : SystemLocale(id: $0) }
    }

    private func session(_ variables: [String]) -> SystemLocale? {
        let environment = ProcessInfo.processInfo.environment
        return variables.lazy.compactMap { environment[$0] }.first { $0.contains("_") }.map(SystemLocale.init)
    }

    private func title(_ locale: SystemLocale?) -> String {
        guard let locale, locale.identifier.contains("_") else { return "Not Set" }
        return locale.title
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

#endif
