//
//  ClockView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import Observation
import SettingsCore

/// What Settings knows of the computer's clock, kept in step with
/// timedate1.
@Observable
final class ClockModel {

    /// `nil` where there's nothing to set it with.
    private(set) var clock: ComputerClock?

    private(set) var timeZones: [TimeZoneChoice] = []

    var problem: String?

    @ObservationIgnored private var client: ClockClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let client = try? await ClockClient.connect() else { return }
        self.client = client
        let changes = await client.changes()
        await refresh()
        timeZones = TimeZoneChoice.choices(await client.timeZones())
        following = Task { [weak self] in
            for await _ in changes {
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        guard let client else { return }
        let clock = await client.read()
        if clock != self.clock { self.clock = clock }
    }

    func setTimeZone(_ zone: TimeZoneChoice) {
        change { $0.timeZone = zone.id } with: { try await $0.setTimeZone(zone.id) }
    }

    func setAutomatic(_ isOn: Bool) {
        change { $0.isAutomatic = isOn } with: { try await $0.setAutomatic(isOn) }
    }

    func setTime(_ date: Date) {
        change { _ in } with: { try await $0.setTime(date) }
    }

    /// Shows a change at once, makes it, and shows what came of it.
    private func change(_ show: (inout ComputerClock) -> Void, with make: @escaping @Sendable (ClockClient) async throws -> Void) {
        guard let client, var clock else { return }
        show(&clock)
        self.clock = clock
        Task {
            do {
                try await make(client)
            } catch SystemChangeFailure.cancelled {
            } catch {
                problem = "\(error)"
            }
            await refresh()
        }
    }
}

/// Date & Time: the computer's clock and time zone, and how the menu bar
/// writes them.
struct ClockView: View {

    let model: ClockModel

    let settings: SettingsModel

    private enum Sheet: String, Identifiable {
        case timeZone
        case time
        var id: String { rawValue }
    }

    @State private var sheet: Sheet?

    var body: some View {
        Form {
            if let clock = model.clock {
                Section {
                    if clock.canBeAutomatic {
                        Toggle("Set Automatically", isOn: Binding(get: { clock.isAutomatic }, set: { model.setAutomatic($0) }))
                            .frame(minHeight: Metrics.minimumTarget)
                            .accessibilityIdentifier("automatic-time")
                    }
                    if !clock.isAutomatic {
                        Button("Set Date and Time…") { sheet = .time }
                            .accessibilityIdentifier("set-time")
                    }
                    ChoiceRow(title: "Time Zone", value: zoneTitle(clock.timeZone)) { sheet = .timeZone }
                        .accessibilityIdentifier("time-zone")
                } footer: {
                    Text(clock.isAutomatic ? "The time comes from the network." : "Everyone who uses this computer has the same time.")
                }
            }
            if settings.appearance.values[.clockFormat] != nil {
                Section("Clock") {
                    Picker("Hours", selection: settings.binding(.clockFormat, default: .twelveHour)) {
                        Text("12-Hour").tag(ClockFormat.twelveHour)
                        Text("24-Hour").tag(ClockFormat.twentyFourHour)
                    }
                    .frame(minHeight: Metrics.minimumTarget)
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("clock-format")
                    toggle("Weekday in the Menu Bar", .clockShowsWeekday, default: true)
                    toggle("Date in the Menu Bar", .clockShowsDate, default: true)
                    toggle("Seconds in the Menu Bar", .clockShowsSeconds, default: false)
                }
            } else if model.clock == nil {
                Section {
                    Text(settings.note ?? "This system has no service to set its clock with.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .navigationTitle("Date & Time")
        .task { await model.start() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .timeZone:
                ChoiceList(
                    title: "Time Zone",
                    items: { query in model.timeZones.filter { $0.matches(query) } },
                    name: { $0.area.isEmpty ? $0.city : $0.city + ", " + $0.area },
                    detail: { $0.offset() }
                ) { zone in
                    self.sheet = nil
                    if let zone { model.setTimeZone(zone) }
                }
            case .time:
                TimeSheet(timeZone: model.clock.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current) { date in
                    self.sheet = nil
                    if let date { model.setTime(date) }
                }
            }
        }
        .alert("Couldn't Change That", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private func toggle(_ title: String, _ key: DesktopKey<Bool>, default value: Bool) -> some View {
        Toggle(title, isOn: settings.binding(key, default: value))
            .frame(minHeight: Metrics.minimumTarget)
            .disabled(!settings.canChange)
            .accessibilityIdentifier(key.name)
    }

    private func zoneTitle(_ name: String) -> String {
        let zone = TimeZoneChoice(id: name)
        return zone.city + " (" + zone.offset() + ")"
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// Sets the clock: the date and the time, as they are when it opens.
private struct TimeSheet: View {

    let timeZone: TimeZone

    /// Called with the time, or `nil` to leave it.
    let done: (Date?) -> Void

    @State private var date = Date()

    @State private var opened = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set Date and Time")
                .font(.headline)
            DatePicker("Date", selection: $date, displayedComponents: .date)
            DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute)
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }
                // The time it took to set it has passed too.
                Button("Set") { done(date.addingTimeInterval(Date().timeIntervalSince(opened))) }
                    .accessibilityIdentifier("time-done")
            }
        }
        .environment(\.timeZone, timeZone)
        .padding(Metrics.screenPadding)
        .frame(minWidth: 320)
    }
}

#endif
