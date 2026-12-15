//
//  DisplaysView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import Observation
import SettingsCore

/// What Settings knows of the screens, kept in step with the window
/// server.
@Observable
final class DisplaysModel {

    private(set) var displays: [Display] = []

    private(set) var status: Status = .connecting

    /// Why the last change didn't happen.
    var problem: String?

    /// A mode that goes back by itself unless it's said to be seen: a
    /// screen may take one it can't show.
    private(set) var trial: Trial?

    struct Trial: Equatable {

        let name: String

        let before: DisplayMode

        /// When it goes back, in seconds.
        static let time = 15
    }

    enum Status: Equatable {

        case connecting

        /// No window server answered that serves its screens.
        case unavailable

        case ready
    }

    @ObservationIgnored private var client: DisplayClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    /// Connects to the session bus, reads the screens, and follows them
    /// from then on. Once.
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let client = try? await DisplayClient.connect() else {
            status = .unavailable
            return
        }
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
        let displays = await client.read()
        status = displays == nil ? .unavailable : .ready
        // The window server has the main one first, so they'd change places
        // as it's chosen.
        let sorted = displays?.sorted { ($0.isBuiltIn ? 0 : 1, $0.name) < ($1.isBuiltIn ? 0 : 1, $1.name) }
        if let sorted, sorted != self.displays {
            self.displays = sorted
        }
    }

    /// The screens windows are on.
    var shown: [Display] {
        displays.filter(\.isShown)
    }

    /// What a screen can be used as.
    func uses(of display: Display) -> [DisplayUse] {
        let others = shown.filter { $0.name != display.name }
        var uses: [DisplayUse] = [.main]
        if !display.isMain {
            uses.append(.extended)
        }
        uses += others.map { .mirror($0.name) }
        if !others.isEmpty || !display.isShown {
            uses.append(.off)
        }
        return uses
    }

    func title(of use: DisplayUse) -> String {
        switch use {
        case .main: "Main Display"
        case .extended: "Extended Display"
        case let .mirror(name): "Mirror of \(displays.first { $0.name == name }?.title ?? name)"
        case .off: "Off"
        }
    }

    func use(_ display: Display, as use: DisplayUse) {
        guard use != display.use else { return }
        apply(to: display, failure: "can't be used that way") { client in
            try await client.use(display, as: use)
        }
    }

    /// Moves a screen to the nearest place beside another.
    func move(_ display: Display, to point: (x: Double, y: Double)) {
        guard let points = DisplayArrangement.moving(display.name, to: point, in: displays) else { return }
        for index in displays.indices {
            if let point = points[displays[index].name] {
                (displays[index].x, displays[index].y) = point
            }
        }
        apply(to: display, failure: "couldn't be moved") { client in
            try await client.move(points)
        }
    }

    func setVariableRefresh(_ display: Display, to isOn: Bool) {
        change(display, \.variableRefresh, to: isOn ? .on : .off, failure: "couldn't be changed") { client in
            try await client.setVariableRefresh(display.name, to: isOn)
        }
    }

    /// Shows a mode, for long enough to say whether it's seen.
    func setMode(_ display: Display, to mode: DisplayMode) {
        let before = DisplayMode(width: display.pixelWidth, height: display.pixelHeight, refresh: display.refresh)
        guard (mode.resolution, mode.refresh) != (before.resolution, before.refresh), let client else { return }
        Task {
            do {
                try await client.setMode(display.name, to: mode)
                let trial = Trial(name: display.name, before: before)
                self.trial = trial
                Task {
                    try? await Task.sleep(for: .seconds(Trial.time))
                    if self.trial == trial {
                        endTrial(keeping: false)
                    }
                }
            } catch {
                problem = "\(display.title) couldn't show \(mode.resolution.title): \(error)"
            }
            await refresh()
        }
    }

    func endTrial(keeping: Bool) {
        guard let trial else { return }
        self.trial = nil
        guard !keeping, let display = displays.first(where: { $0.name == trial.name }) else { return }
        apply(to: display, failure: "couldn't go back") { client in
            try await client.setMode(trial.name, to: trial.before)
        }
    }

    /// Turns a screen.
    func rotate(_ display: Display, to rotation: DisplayRotation) {
        change(display, \.rotation, to: rotation, failure: "couldn't be turned") { client in
            try await client.rotate(display.name, to: rotation)
        }
    }

    /// Makes everything on a screen larger or smaller.
    func scale(_ display: Display, to scale: Double) {
        change(display, \.scale, to: scale, failure: "couldn't be scaled") { client in
            try await client.scale(display.name, to: scale)
        }
    }

    /// Changes a screen. It's shown at once, and read again after, whether
    /// or not it was changed.
    private func change<Value: Equatable>(
        _ display: Display,
        _ property: WritableKeyPath<Display, Value>,
        to value: Value,
        failure: String,
        _ apply: @escaping (DisplayClient) async throws -> Void
    ) {
        guard let client, let index = displays.firstIndex(where: { $0.id == display.id }),
              displays[index][keyPath: property] != value
        else { return }
        displays[index][keyPath: property] = value
        self.apply(to: display, failure: failure, apply)
    }

    private func apply(to display: Display, failure: String, _ apply: @escaping (DisplayClient) async throws -> Void) {
        guard let client else { return }
        Task {
            do {
                try await apply(client)
            } catch {
                problem = "\(display.title) \(failure): \(error)"
            }
            await refresh()
        }
    }
}

/// Displays: where the screens are, what each shows and how large things
/// are on it, and Night Light.
struct DisplaysView: View {

    let model: DisplaysModel

    let settings: SettingsModel

    var body: some View {
        Group {
            switch model.status {
            case .connecting:
                ProgressView()
            case .unavailable:
                EmptyState("No Displays", message: "The desktop's window server didn't answer, so the screens can't be read or changed here.")
            case .ready:
                Form {
                    if model.shown.count > 1, model.shown.allSatisfy(\.canBeArranged) {
                        Section {
                            DisplayArrangementView(displays: model.shown) { model.move($0, to: $1) }
                        } header: {
                            Text("Arrangement")
                        } footer: {
                            Text("Drag the displays to where they stand. The pointer goes from one to the next where they meet.")
                        }
                    }
                    ForEach(model.displays) { display in
                        Section {
                            rows(of: display)
                        } header: {
                            Text(display.title)
                        } footer: {
                            Text(display.detail)
                        }
                    }
                    if model.displays.contains(where: \.canBeTinted), settings.appearance.values.has(DesktopValues.nightLightNamespace) {
                        nightLight
                    }
                }
            }
        }
        .navigationTitle("Displays")
        .task {
            await model.start()
        }
        .alert("Displays", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
        .alert("Keep This Resolution?", isPresented: trialIsShown) {
            Button("Keep") { model.endTrial(keeping: true) }
            Button("Go Back", role: .cancel) { model.endTrial(keeping: false) }
        } message: {
            Text("It goes back to what it was in \(DisplaysModel.Trial.time) seconds unless you keep it.")
        }
    }

    // MARK: A screen

    @ViewBuilder
    private func rows(of display: Display) -> some View {
        if display.canBeArranged, model.displays.count > 1 {
            Picker("Use As", selection: use(of: display)) {
                ForEach(model.uses(of: display), id: \.self) { use in
                    Text(model.title(of: use)).tag(use)
                }
            }
            .accessibilityIdentifier("use-\(display.name)")
        }
        if display.isOn {
            if display.isShown, !display.modes.isEmpty {
                Picker("Resolution", selection: resolution(of: display)) {
                    ForEach(display.resolutions, id: \.self) { resolution in
                        Text(display.title(of: resolution)).tag(resolution)
                    }
                    if !display.resolutions.contains(display.resolution) {
                        Text(display.resolution.title).tag(display.resolution)
                    }
                }
                .accessibilityIdentifier("resolution-\(display.name)")
                if let rate = display.refreshRate, display.refreshRates.count > 1 {
                    Picker("Refresh Rate", selection: Binding(get: { rate }, set: { model.setMode(display, to: $0) })) {
                        ForEach(display.refreshRates, id: \.self) { mode in
                            Text(mode.refreshTitle).tag(mode)
                        }
                    }
                    .accessibilityIdentifier("refresh-\(display.name)")
                }
            }
            if display.variableRefresh != .unavailable {
                Toggle("Variable Refresh Rate", isOn: Binding(
                    get: { display.variableRefresh == .on },
                    set: { model.setVariableRefresh(display, to: $0) }
                ))
                .accessibilityIdentifier("variable-\(display.name)")
            }
            if display.isShown {
                Picker("Scale", selection: scale(of: display)) {
                    ForEach(display.scales, id: \.self) { scale in
                        Text(display.title(ofScale: scale)).tag(scale)
                    }
                }
                .disabled(display.scales.count < 2)
                .accessibilityIdentifier("scale-\(display.name)")
            }
            Picker("Rotation", selection: rotation(of: display)) {
                ForEach(DisplayRotation.allCases) { rotation in
                    Text(rotation.title).tag(rotation)
                }
            }
            .accessibilityIdentifier("rotation-\(display.name)")
        }
    }

    private func use(of display: Display) -> Binding<DisplayUse> {
        Binding(get: { display.use }, set: { model.use(display, as: $0) })
    }

    private func resolution(of display: Display) -> Binding<DisplayMode.Resolution> {
        Binding(
            get: { display.resolution },
            set: { resolution in
                guard resolution != display.resolution, let mode = display.mode(for: resolution) else { return }
                model.setMode(display, to: mode)
            }
        )
    }

    private func rotation(of display: Display) -> Binding<DisplayRotation> {
        Binding(
            get: { model.displays.first { $0.id == display.id }?.rotation ?? display.rotation },
            set: { model.rotate(display, to: $0) }
        )
    }

    private func scale(of display: Display) -> Binding<Double> {
        Binding(
            get: { model.displays.first { $0.id == display.id }?.scale ?? display.scale },
            set: { model.scale(display, to: $0) }
        )
    }

    // MARK: Night Light

    private var nightLight: some View {
        Section {
            Toggle("Night Light", isOn: settings.binding(.nightLight, default: false))
                .accessibilityIdentifier("night-light")
            if settings.appearance.values[.nightLight] == true {
                Picker("Schedule", selection: settings.binding(.nightLightFollowsSun, default: true)) {
                    Text("Sunset to Sunrise").tag(true)
                    Text("Custom").tag(false)
                }
                .accessibilityIdentifier("night-light-schedule")
                if settings.appearance.values[.nightLightFollowsSun] == false {
                    DatePicker("From", selection: time(.nightLightStart, default: 20), displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("night-light-from")
                    DatePicker("To", selection: time(.nightLightEnd, default: 6), displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("night-light-to")
                }
                SettingSlider(title: "Color Temperature", value: warmth, range: 0 ... 1, low: "Less Warm", high: "More Warm")
                    .accessibilityIdentifier("night-light-temperature")
            }
        } header: {
            Text("Night Light")
        } footer: {
            Text("The displays' colors are warmer in the evening.")
        }
    }

    private var warmth: Binding<Double> {
        let temperature = settings.binding(.nightLightTemperature, default: NightLight.defaultTemperature)
        return Binding(
            get: { NightLight.warmth(temperature.wrappedValue) },
            set: { temperature.wrappedValue = NightLight.temperature($0) }
        )
    }

    private func time(_ key: DesktopKey<Double>, default hours: Double) -> Binding<Date> {
        let hours = settings.binding(key, default: hours)
        return Binding(get: { NightLight.date(hours: hours.wrappedValue) }, set: { hours.wrappedValue = NightLight.hours($0) })
    }

    // MARK: Alerts

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }

    private var trialIsShown: Binding<Bool> {
        Binding(get: { model.trial != nil }, set: { if !$0 { model.endTrial(keeping: false) } })
    }
}

#endif
