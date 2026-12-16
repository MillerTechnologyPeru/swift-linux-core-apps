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

    /// The built-in screen's light and the keyboard's, where there are any.
    private(set) var screenLight: Backlight?

    private(set) var keyboardLight: Backlight?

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

    /// Looks at how bright the lights are for as long as the pane is there:
    /// the kernel doesn't say when a key changes them.
    func followLights() async {
        while !Task.isCancelled {
            let screen = Backlight.screen(), keyboard = Backlight.keyboard()
            if screen != screenLight { screenLight = screen }
            if keyboard != keyboardLight { keyboardLight = keyboard }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func set(_ light: Backlight) {
        guard let client else { return }
        if light.subsystem == "backlight" {
            screenLight = light
        } else {
            keyboardLight = light
        }
        Task {
            do {
                try await client.set(light)
            } catch {
                problem = "The brightness couldn't be changed: \(error)"
            }
        }
    }

    func limitCharging(_ isOn: Bool) {
        guard let client, let limit = state.chargeLimit else { return }
        state.chargeLimit?.isOn = isOn
        Task {
            do {
                try await client.set(limit, isOn: isOn)
            } catch {
                problem = "The battery's charging couldn't be limited: \(error)"
            }
            await refresh()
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

/// Power: the battery, the lights, the power mode, what the computer does
/// when it isn't used, and its power button.
struct PowerView: View {

    let model: PowerModel

    /// The desktop's settings, for what it does when it's left unused.
    let settings: SettingsModel

    var body: some View {
        let state = model.state
        // What the desktop does by itself, which one from before it did
        // doesn't have.
        let hasOptions = settings.appearance.values.has(DesktopValues.powerNamespace)
        Form {
            if let battery = state.battery {
                Section {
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
                    if let health = state.batteryHealth {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Battery Health")
                                Text(health.detail)
                                    .font(.footnote)
                                    .foregroundStyle(Color.secondary)
                            }
                            Spacer(minLength: 0)
                            Text(health.title)
                                .foregroundStyle(Color.secondary)
                        }
                        .frame(minHeight: Metrics.minimumTarget)
                        .accessibilityIdentifier("battery-health")
                    }
                    if hasOptions {
                        Toggle("Percentage in the Menu Bar", isOn: settings.binding(.showsBatteryPercentage, default: false))
                            .frame(minHeight: Metrics.minimumTarget)
                            .disabled(!settings.canChange)
                            .accessibilityIdentifier("battery-percentage")
                    }
                    if let limit = state.chargeLimit {
                        Toggle("Limit Charging", isOn: Binding(get: { limit.isOn }, set: { model.limitCharging($0) }))
                            .frame(minHeight: Metrics.minimumTarget)
                            .accessibilityIdentifier("charge-limit")
                    }
                } header: {
                    Text("Battery")
                } footer: {
                    if let limit = state.chargeLimit {
                        Text(limit.detail)
                    }
                }
            }
            if model.screenLight != nil || model.keyboardLight != nil {
                Section("Brightness") {
                    if let light = model.screenLight {
                        SettingSlider(title: "Screen", value: level(of: light), range: 0 ... 1, low: "Dim", high: "Bright")
                            .accessibilityIdentifier("screen-brightness")
                    }
                    if let light = model.keyboardLight {
                        SettingSlider(title: "Keyboard", value: level(of: light), range: 0 ... 1, low: "Off", high: "Bright")
                            .accessibilityIdentifier("keyboard-brightness")
                    }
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
                    if hasOptions, state.battery != nil, state.modes.contains(.powerSaver) {
                        Toggle("Low Power When the Battery Is Low", isOn: settings.binding(.savesPowerOnLowBattery, default: true))
                            .frame(minHeight: Metrics.minimumTarget)
                            .disabled(!settings.canChange)
                            .accessibilityIdentifier("automatic-saver")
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
                .frame(minHeight: Metrics.minimumTarget)
                .accessibilityIdentifier("screen-off-delay")
                if hasOptions {
                    Toggle("Dim Them First", isOn: settings.binding(.dimsWhenIdle, default: true))
                        .frame(minHeight: Metrics.minimumTarget)
                        .disabled(!settings.canChange || delay.wrappedValue == 0)
                        .accessibilityIdentifier("dim-when-idle")
                }
                Toggle("Lock When They Turn Off", isOn: locks)
                    .frame(minHeight: Metrics.minimumTarget)
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("lock-when-idle")
                if hasOptions, state.canSleep {
                    if state.battery != nil {
                        sleepPicker("Sleep on the Battery After", isOnBattery: true)
                        sleepPicker("Sleep on the Power Adapter After", isOnBattery: false)
                    } else {
                        sleepPicker("Sleep After", isOnBattery: false)
                    }
                }
            } header: {
                Text("When It's Not Used")
            } footer: {
                Text(settings.note ?? "A key or the pointer turns the screens back on.")
            }
            if hasOptions, state.hasPowerButton {
                Section {
                    Picker("Power Button", selection: settings.binding(.powerButton, default: .interactive)) {
                        ForEach(PowerButtonAction.allCases.filter { $0 != .suspend || state.canSleep }) { action in
                            Text(action.title).tag(action)
                        }
                    }
                    .frame(minHeight: Metrics.minimumTarget)
                    .disabled(!settings.canChange)
                    .accessibilityIdentifier("power-button")
                }
            }
        }
        .navigationTitle("Power")
        .task {
            await model.start()
            await model.followLights()
        }
        .alert("Power", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private func level(of light: Backlight) -> Binding<Double> {
        Binding(get: { light.level }, set: {
            var changed = light
            changed.level = $0
            model.set(changed)
        })
    }

    private func sleepPicker(_ title: String, isOnBattery: Bool) -> some View {
        let delay = settings.appearance.values.sleepDelay(isOnBattery: isOnBattery)
        return Picker(title, selection: Binding(get: { delay }, set: { seconds in
            if seconds > 0 {
                settings.set(isOnBattery ? .sleepDelayOnBattery : .sleepDelayOnPower, to: Int32(clamping: seconds))
            }
            settings.set(isOnBattery ? .idleActionOnBattery : .idleActionOnPower, to: seconds > 0 ? .suspend : .nothing)
        })) {
            ForEach(ScreenOffDelay.choices(current: delay), id: \.self) { seconds in
                Text(ScreenOffDelay.title(seconds)).tag(seconds)
            }
        }
        .frame(minHeight: Metrics.minimumTarget)
        .disabled(!settings.canChange)
        .accessibilityIdentifier(isOnBattery ? "sleep-on-battery" : "sleep-on-power")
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
