//
//  PowerView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Observation
import SettingsCore

/// What Settings knows of the computer's battery and power modes, kept in
/// step with UPower and power-profiles-daemon.
@Observable
final class PowerModel {

    private(set) var state = PowerState()

    /// Why the last change didn't happen.
    var problem: String?

    @ObservationIgnored private var client: PowerClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    /// Connects to the system bus, reads power, and follows it from then
    /// on. Once.
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let client = try? await PowerClient.connect() else { return }
        self.client = client
        let changes = await client.changes()
        await refresh()
        following = Task { [weak self] in
            for await _ in changes {
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        guard let client else { return }
        let state = await client.read()
        if state != self.state {
            self.state = state
        }
    }

    func select(_ mode: PowerMode) {
        guard let client, mode != state.activeMode else { return }
        let old = state.activeMode
        state.activeMode = mode
        Task {
            do {
                try await client.select(mode)
            } catch {
                state.activeMode = old
                problem = "The power mode couldn't be changed: \(error)"
            }
            await refresh()
        }
    }
}

/// Power: the battery, the power mode, and when the screens turn off and
/// lock.
struct PowerView: View {

    let model: PowerModel

    /// The desktop's settings, for what it does when it's left unused.
    let settings: SettingsModel

    var body: some View {
        let state = model.state
        Form {
            if let battery = state.battery {
                Section("Battery") {
                    HStack(spacing: 12) {
                        Image(systemName: battery.symbolName)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(battery.levelTitle)
                            Text(battery.statusTitle)
                                .font(.footnote)
                                .foregroundStyle(Color.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Metrics.minimumTarget)
                    .accessibilityIdentifier("battery")
                }
            }
            if state.hasModes {
                Section {
                    ForEach(state.modes) { mode in
                        ModeRow(mode: mode, isChecked: state.activeMode == mode) {
                            model.select(mode)
                        }
                        .accessibilityIdentifier("mode-\(mode.rawValue)")
                    }
                } header: {
                    Text("Power Mode")
                } footer: {
                    if let degraded = state.degradedTitle {
                        Text(degraded)
                    }
                }
            }
            Section {
                Picker("Screens Off After", selection: delay) {
                    ForEach(ScreenOffDelay.choices(current: settings.appearance.screenOffDelay), id: \.self) { seconds in
                        Text(ScreenOffDelay.title(seconds)).tag(seconds)
                    }
                }
                .disabled(!settings.canChange)
                .accessibilityIdentifier("screen-off-delay")
                Toggle("Lock When They Turn Off", isOn: locks)
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("lock-when-idle")
            } header: {
                Text("When It's Not Used")
            } footer: {
                Text(settings.note ?? "A key or the pointer turns the screens back on.")
            }
        }
        .navigationTitle("Power")
        .task {
            await model.start()
        }
        .alert("Power", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var delay: Binding<UInt32> {
        Binding(
            get: { settings.appearance.screenOffDelay ?? 0 },
            set: { settings.set(.idleDelay, to: .uint32($0)) }
        )
    }

    private var locks: Binding<Bool> {
        Binding(
            get: { settings.appearance.locksWhenIdle ?? false },
            set: { settings.set(.lockEnabled, to: .bool($0)) }
        )
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// A power mode to choose: its name and what it does, checked when it's
/// the one the computer is in.
private struct ModeRow: View {

    let mode: PowerMode

    let isChecked: Bool

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.title)
                        .foregroundStyle(Color.primary)
                    Text(mode.detail)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
                Spacer()
                if isChecked {
                    Image(systemName: "checkmark")
                }
            }
            .frame(minHeight: Metrics.minimumTarget)
            .contentShape(Rectangle())
        }
        .plainButton()
    }
}

#endif
