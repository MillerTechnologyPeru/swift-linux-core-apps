//
//  MouseView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Observation
import SettingsCore

/// The kinds of pointing device connected, kept in step with the window
/// server.
@Observable
final class PointersModel {

    /// `nil` when no window server told them, and they may all be there.
    private(set) var devices: Set<PointingDevice>?

    private(set) var isConnecting = true

    @ObservationIgnored private var client: PointingDeviceClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    /// Connects to the session bus, reads the kinds, and follows them from
    /// then on. Once.
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        defer { isConnecting = false }
        guard let client = try? await PointingDeviceClient.connect() else { return }
        self.client = client
        let changes = await client.changes()
        await refresh()
        following = Task { [weak self] in
            for await _ in changes {
                await self?.refresh()
            }
        }
    }

    private func refresh() async {
        guard let client else { return }
        let devices = await client.read()
        if devices != self.devices {
            self.devices = devices
        }
    }
}

/// Mouse & Touchpad: how fast each device moves the pointer, which way it
/// scrolls, and what clicks. Only devices that are there are shown.
struct MouseView: View {

    let model: PointersModel

    let settings: SettingsModel

    /// What the last click in the trial area was.
    @State private var lastClick = "Click or scroll here."

    var body: some View {
        Group {
            if model.isConnecting {
                ProgressView()
            } else if !settings.appearance.values.has(DesktopValues.mouseNamespace) {
                EmptyState("Not Available", message: settings.note ?? "This desktop doesn't have settings for the mouse and touchpad.")
            } else {
                form
            }
        }
        .navigationTitle("Mouse & Touchpad")
        .task {
            await model.start()
        }
    }

    private var form: some View {
        Form {
            if let note = settings.note {
                Section {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            Section {
                Picker("Primary Button", selection: settings.binding(.leftHanded, default: false)) {
                    Text("Left").tag(false)
                    Text("Right").tag(true)
                }
                .accessibilityIdentifier("primary-button")
            } footer: {
                if model.devices?.isEmpty == true {
                    Text("No mouse or touchpad is connected.")
                }
            }
            if has(.mouse) {
                mouse
            }
            if has(.touchpad) {
                touchpad
            }
            if has(.pointingStick) {
                pointingStick
            }
            trial
        }
        .disabled(!settings.canChange)
    }

    private func has(_ device: PointingDevice) -> Bool {
        model.devices?.contains(device) ?? true
    }

    private var mouse: some View {
        Section("Mouse") {
            SpeedSlider(title: "Pointer Speed", speed: settings.binding(.mouseSpeed, default: 0))
                .accessibilityIdentifier("mouse-speed")
            Toggle("Acceleration", isOn: acceleration(.mouseAcceleration))
                .accessibilityIdentifier("mouse-acceleration")
            Toggle("Natural Scrolling", isOn: settings.binding(.mouseScrollsNaturally, default: false))
                .accessibilityIdentifier("mouse-natural-scrolling")
        }
    }

    private var touchpad: some View {
        Section {
            Picker("Touchpad", selection: settings.binding(.touchpadUse, default: .always)) {
                ForEach(TouchpadUse.allCases, id: \.self) { use in
                    Text(use.title).tag(use)
                }
            }
            .accessibilityIdentifier("touchpad-use")
            SpeedSlider(title: "Pointer Speed", speed: settings.binding(.touchpadSpeed, default: 0))
                .accessibilityIdentifier("touchpad-speed")
            Toggle("Tap to Click", isOn: settings.binding(.tapToClick, default: true))
                .accessibilityIdentifier("tap-to-click")
            Picker("Secondary Click", selection: settings.binding(.secondaryClick, default: .automatic)) {
                ForEach(SecondaryClick.allCases, id: \.self) { click in
                    Text(click.title).tag(click)
                }
            }
            .accessibilityIdentifier("secondary-click")
            Picker("Scroll With", selection: edgeScrolling) {
                Text("Two Fingers").tag(false)
                Text("The Edge").tag(true)
            }
            .accessibilityIdentifier("scroll-method")
            Toggle("Natural Scrolling", isOn: settings.binding(.touchpadScrollsNaturally, default: true))
                .accessibilityIdentifier("touchpad-natural-scrolling")
            Toggle("Ignore While Typing", isOn: settings.binding(.disabledWhileTyping, default: true))
                .accessibilityIdentifier("disable-while-typing")
        } header: {
            Text("Touchpad")
        } footer: {
            Text("With natural scrolling the content follows your fingers.")
        }
    }

    private var pointingStick: some View {
        Section("Pointing Stick") {
            SpeedSlider(title: "Pointer Speed", speed: settings.binding(.pointingStickSpeed, default: 0))
                .accessibilityIdentifier("pointing-stick-speed")
            Toggle("Acceleration", isOn: acceleration(.pointingStickAcceleration))
                .accessibilityIdentifier("pointing-stick-acceleration")
        }
    }

    /// Somewhere to try a click, a double click, a secondary click and
    /// scrolling.
    private var trial: some View {
        Section("Try It") {
            Text(lastClick)
                .frame(maxWidth: .infinity, minHeight: 64)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { lastClick = "Double click" }
                .onTapGesture { lastClick = "Click" }
                .contextMenu {
                    Button("Secondary click") { lastClick = "Secondary click" }
                }
                .accessibilityIdentifier("pointer-trial")
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(1 ..< 31, id: \.self) { line in
                        Text("Line \(line)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 120)
            .accessibilityIdentifier("scroll-trial")
        }
    }

    /// On is the device's own, which is to accelerate.
    private func acceleration(_ key: DesktopKey<PointerAcceleration>) -> Binding<Bool> {
        Binding(
            get: { settings.appearance.values[key]?.isOn ?? true },
            set: { settings.set(key, to: $0 ? .automatic : .off) }
        )
    }

    /// Turning a method on turns the other off.
    private var edgeScrolling: Binding<Bool> {
        Binding(
            get: { settings.appearance.values[.edgeScrolling] ?? false },
            set: { settings.set($0 ? .edgeScrolling : .twoFingerScrolling, to: true) }
        )
    }
}

/// A slider for a number that's set once the knob is let go, and not at
/// each place it passes.
struct SettingSlider: View {

    let title: String

    let value: Binding<Double>

    let range: ClosedRange<Double>

    let low: String

    let high: String

    /// Where the knob is while it's dragged.
    @State private var dragged: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            HStack(spacing: 8) {
                Text(low)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                Slider(value: Binding(get: { dragged ?? value.wrappedValue }, set: { dragged = $0 }), in: range) { isEditing in
                    if !isEditing, let dragged {
                        value.wrappedValue = dragged
                        self.dragged = nil
                    }
                }
                Text(high)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(minHeight: Metrics.minimumTarget)
    }
}

private struct SpeedSlider: View {

    let title: String

    let speed: Binding<Double>

    var body: some View {
        SettingSlider(title: title, value: speed, range: -1 ... 1, low: "Slow", high: "Fast")
    }
}

#endif
