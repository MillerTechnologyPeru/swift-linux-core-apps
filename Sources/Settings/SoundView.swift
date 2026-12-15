//
//  SoundView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Observation
import SettingsCore

/// What Settings knows of the computer's sound, kept in step with the
/// sound server.
@Observable
final class SoundModel {

    private(set) var state = SoundState()

    /// Until the server answers, or there's none.
    private(set) var isConnecting = true

    /// How loud the input is now, from 0 to 1.
    private(set) var inputLevel = 0.0

    @ObservationIgnored private var client: SoundClient?

    @ObservationIgnored private var hasStarted = false

    /// How many views show the input's level: none has the microphone on.
    @ObservationIgnored private var meters = 0

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        client = SoundClient(
            changed: { [weak self] in self?.heard($0) },
            level: { [weak self] in self?.inputLevel = $0 }
        )
        if client != nil {
            // The client waits for a server for as long as it takes.
            try? await Task.sleep(for: .seconds(2))
        }
        isConnecting = false
    }

    private func heard(_ state: SoundState) {
        isConnecting = false
        if state != self.state {
            self.state = state
        }
        meter()
    }

    func startMeter() {
        meters += 1
        meter()
    }

    func stopMeter() {
        meters -= 1
        meter()
    }

    private func meter() {
        let input = meters > 0 ? state.input?.name : nil
        client?.meter(input)
        if input == nil {
            inputLevel = 0
        }
    }

    // MARK: Changing

    // Each is shown at once, and the server's answer follows.

    private func change(_ device: String, input: Bool, _ body: (inout SoundDevice) -> Void) {
        let devices: WritableKeyPath<SoundState, [SoundDevice]> = input ? \.inputs : \.outputs
        guard let index = state[keyPath: devices].firstIndex(where: { $0.name == device }) else { return }
        body(&state[keyPath: devices][index])
    }

    func use(_ place: SoundPlace, input: Bool) {
        if input {
            state.defaultInput = place.device
        } else {
            state.defaultOutput = place.device
        }
        if let port = place.port {
            change(place.device, input: input) { $0.port = port }
        }
        client?.use(place, input: input)
    }

    func use(profile: String, of device: SoundDevice) {
        client?.use(profile: profile, of: device.card)
    }

    func setVolume(_ volume: Double, of device: SoundDevice, input: Bool) {
        change(device.name, input: input) { $0.level.volume = volume }
        client?.setVolume(volume, of: device.name, input: input)
        // As a slider should, turning it up lets it sound again.
        if device.level.isMuted, volume > 0 {
            setMuted(false, of: device, input: input)
        }
    }

    func setMuted(_ isMuted: Bool, of device: SoundDevice, input: Bool) {
        change(device.name, input: input) { $0.level.isMuted = isMuted }
        client?.setMuted(isMuted, of: device.name, input: input)
    }

    func setBalance(_ balance: Double, of device: SoundDevice) {
        change(device.name, input: false) { $0.balance = balance }
        client?.setBalance(balance, of: device.name)
    }

    func setFade(_ fade: Double, of device: SoundDevice) {
        change(device.name, input: false) { $0.fade = fade }
        client?.setFade(fade, of: device.name)
    }

    func setSubwoofer(_ level: Double, of device: SoundDevice) {
        change(device.name, input: false) { $0.subwoofer = level }
        client?.setSubwoofer(level, of: device.name)
    }

    func setVolume(_ volume: Double, of app: SoundApp) {
        for stream in app.streams {
            if let index = state.streams.firstIndex(where: { $0.index == stream.index }) {
                state.streams[index].level.volume = volume
            }
            client?.setVolume(volume, of: stream)
        }
    }

    func setMuted(_ isMuted: Bool, of app: SoundApp) {
        for stream in app.streams {
            client?.setMuted(isMuted, of: stream)
        }
    }

    func setAlerts(_ level: SoundLevel) {
        state.alerts = level
        client?.setAlerts(level)
    }

    func test(channel: Int, of device: SoundDevice) {
        client?.test(channel: channel, of: device.name)
    }
}

/// Sound: what it comes out of and goes in through, how loud each app is,
/// and alerts.
struct SoundView: View {

    let model: SoundModel

    let settings: SettingsModel

    var body: some View {
        Group {
            if model.isConnecting {
                ProgressView()
            } else if !model.state.isAvailable {
                EmptyState("No Sound", message: "No sound server is running on this computer.")
            } else {
                form
            }
        }
        .navigationTitle("Sound")
        .task {
            await model.start()
        }
        .onAppear { model.startMeter() }
        .onDisappear { model.stopMeter() }
    }

    private var form: some View {
        Form {
            output
            input
            apps
            alerts
        }
    }

    /// How far volume sliders go.
    private var range: ClosedRange<Double> {
        0 ... (settings.appearance.values[.louderThanFull] == true ? 1.5 : 1)
    }

    // MARK: Output

    private var output: some View {
        Section("Output") {
            if let device = model.state.output {
                placePicker("Play Through", devices: model.state.outputs, current: device, input: false)
                    .accessibilityIdentifier("output")
                profilePicker(device)
                VolumeRow(
                    title: "Volume", level: device.level, range: range,
                    setVolume: { model.setVolume($0, of: device, input: false) },
                    setMuted: { model.setMuted($0, of: device, input: false) }
                )
                .accessibilityIdentifier("output-volume")
                if settings.appearance.values[.louderThanFull] != nil {
                    Toggle("Louder than 100%", isOn: settings.binding(.louderThanFull, default: false))
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("louder")
                }
                if let balance = device.balance {
                    part("Balance", balance, low: "Left", high: "Right") { model.setBalance($0, of: device) }
                }
                if let fade = device.fade {
                    part("Fade", fade, low: "Back", high: "Front") { model.setFade($0, of: device) }
                }
                if let subwoofer = device.subwoofer {
                    part("Subwoofer", subwoofer, low: "Less", high: "More") { model.setSubwoofer($0, of: device) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Test")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(Array(device.channels.enumerated()), id: \.offset) { channel, title in
                            Button(title) { model.test(channel: channel, of: device) }
                                .accessibilityIdentifier("test-\(channel)")
                        }
                    }
                }
                .padding(.vertical, 8)
            } else {
                Text("Nothing to play through is connected.")
                    .foregroundStyle(Color.secondary)
            }
        }
    }

    private func part(_ title: String, _ value: Double, low: String, high: String, set: @escaping (Double) -> Void) -> some View {
        SettingSlider(title: title, value: Binding(get: { value }, set: { set(abs($0) < 0.04 ? 0 : $0) }), range: -1 ... 1, low: low, high: high)
            .accessibilityIdentifier("output-\(title.lowercased())")
    }

    // MARK: Input

    private var input: some View {
        Section("Input") {
            if let device = model.state.input {
                placePicker("Record With", devices: model.state.inputs, current: device, input: true)
                    .accessibilityIdentifier("input")
                // A card's profile is above, when it plays too.
                if device.card != model.state.output?.card {
                    profilePicker(device)
                }
                VolumeRow(
                    title: "Volume", level: device.level, range: 0 ... 1,
                    setVolume: { model.setVolume($0, of: device, input: true) },
                    setMuted: { model.setMuted($0, of: device, input: true) }
                )
                .accessibilityIdentifier("input-volume")
                HStack(spacing: 12) {
                    Text("Level")
                    LevelBar(level: device.level.isMuted ? 0 : model.inputLevel)
                }
                .frame(minHeight: Metrics.minimumTarget)
                .accessibilityIdentifier("input-level")
            } else {
                Text("No microphone is connected.")
                    .foregroundStyle(Color.secondary)
            }
        }
    }

    private func placePicker(_ title: String, devices: [SoundDevice], current: SoundDevice, input: Bool) -> some View {
        let places = SoundPlace.places(of: devices)
        let chosen = SoundPlace.current(of: current)?.id ?? ""
        return Picker(title, selection: Binding(get: { chosen }, set: { id in
            if let place = places.first(where: { $0.id == id }) {
                model.use(place, input: input)
            }
        })) {
            ForEach(places) { place in
                Text(place.title).tag(place.id)
            }
        }
    }

    @ViewBuilder private func profilePicker(_ device: SoundDevice) -> some View {
        let profiles = device.usableProfiles
        if profiles.count > 1 {
            Picker("Configuration", selection: Binding(get: { device.profile }, set: { model.use(profile: $0, of: device) })) {
                ForEach(profiles) { profile in
                    Text(profile.title).tag(profile.name)
                }
            }
        }
    }

    // MARK: Apps and alerts

    @ViewBuilder private var apps: some View {
        let apps = model.state.apps
        Section {
            ForEach(apps) { app in
                VolumeRow(
                    title: app.name, level: app.level, range: 0 ... 1,
                    setVolume: { model.setVolume($0, of: app) },
                    setMuted: { model.setMuted($0, of: app) }
                )
                .accessibilityIdentifier("app-\(app.name)")
            }
            if apps.isEmpty {
                Text("No app is making sound.")
                    .foregroundStyle(Color.secondary)
            }
        } header: {
            Text("Apps")
        }
    }

    @ViewBuilder private var alerts: some View {
        let values = settings.appearance.values
        if values[.eventSounds] != nil || model.state.alerts != nil {
            Section {
                if values[.eventSounds] != nil {
                    Toggle("Play Alerts", isOn: settings.binding(.eventSounds, default: true))
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("event-sounds")
                }
                if values[.eventSounds] ?? true {
                    if values[.alertSound] != nil {
                        Picker("Alert Sound", selection: settings.binding(.alertSound, default: .chime)) {
                            ForEach(AlertSound.allCases, id: \.self) { sound in
                                Text(sound.title).tag(sound)
                            }
                        }
                        .disabled(!settings.canChange)
                        .accessibilityIdentifier("alert-sound")
                    }
                    if let level = model.state.alerts {
                        VolumeRow(
                            title: "Alert Volume", level: level, range: 0 ... 1,
                            setVolume: { model.setAlerts(SoundLevel(volume: $0)) },
                            setMuted: { model.setAlerts(SoundLevel(volume: level.volume, isMuted: $0)) }
                        )
                        .accessibilityIdentifier("alert-volume")
                    }
                }
            } header: {
                Text("Alerts")
            } footer: {
                Text("Notifications play the alert, and apps may play sounds of their own.")
            }
        }
    }
}

/// How loud something is, with a button that mutes it.
private struct VolumeRow: View {

    let title: String

    let level: SoundLevel

    let range: ClosedRange<Double>

    let setVolume: (Double) -> Void

    let setMuted: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(level.isMuted ? "Muted" : "\(Int((level.volume * 100).rounded()))%")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
            HStack(spacing: 8) {
                Button { setMuted(!level.isMuted) } label: {
                    Image(systemName: level.isMuted ? "speaker.slash" : "speaker.wave.2")
                        .frame(width: 24)
                }
                .accessibilityLabel(level.isMuted ? "Unmute \(title)" : "Mute \(title)")
                Slider(
                    value: Binding(get: { min(level.volume, range.upperBound) }, set: setVolume),
                    in: range
                )
            }
        }
        .frame(minHeight: Metrics.minimumTarget)
    }
}

/// How loud an input is, moving as it's spoken into.
private struct LevelBar: View {

    let level: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.25))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * shown)
            }
        }
        .frame(height: 6)
    }

    /// Loudness is heard in steps of ten times, so quiet sounds show too.
    private var shown: Double {
        level.squareRoot()
    }
}

#endif
