//
//  BluetoothView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Observation
import SettingsCore

/// What Settings knows of the computer's Bluetooth, kept in step with
/// BlueZ, and the pairing under way.
@Observable
final class BluetoothModel {

    private(set) var state = BluetoothState()

    private(set) var hasRead = false

    /// Whether there's a system bus to ask.
    private(set) var hasBus = true

    /// The devices being connected, let go or forgotten, by their IDs.
    private(set) var busy = Set<String>()

    /// The device being paired with.
    private(set) var pairing: BluetoothDevice?

    /// What the pairing asks, when it asks something.
    private(set) var prompt: BluetoothPairingPrompt?

    /// Why the last change didn't happen.
    var problem: String?

    @ObservationIgnored private var client: BluetoothClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: [Task<Void, Never>] = []

    /// Whether the pane is showing, which is when the computer looks for
    /// devices.
    @ObservationIgnored private var isShown = false

    /// Connects to the system bus, reads Bluetooth, follows it from then
    /// on, and serves the pairing agent. Once.
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let client = try? await BluetoothClient.connect() else {
            hasBus = false
            hasRead = true
            return
        }
        self.client = client
        let changes = await client.changes()
        await refresh()
        following.append(Task { [weak self] in
            for await _ in changes {
                await self?.refresh()
            }
        })
        // Without BlueZ there's no one to take an agent.
        if let prompts = try? await client.pairingPrompts() {
            following.append(Task { [weak self] in
                for await prompt in prompts {
                    self?.prompt = prompt
                }
            })
        }
    }

    func refresh() async {
        guard let client else { return }
        let state = await client.read()
        if state != self.state {
            self.state = state
        }
        hasRead = true
    }

    var note: String? {
        if !hasBus {
            return "There's no system bus, so there's no Bluetooth to show here."
        }
        return hasRead ? state.note : nil
    }

    // MARK: Looking

    /// The pane came on screen: look for devices while it's there.
    func appeared() async {
        isShown = true
        await start()
        await look(true)
    }

    func disappeared() {
        isShown = false
        Task { await look(false) }
    }

    private func look(_ isLooking: Bool) async {
        guard let client, let adapter = state.adapter, state.isPowered, state.isDiscovering != isLooking else { return }
        // Refused when another program is looking too, which is fine.
        try? await client.setDiscovering(isLooking, adapter: adapter)
        await refresh()
    }

    // MARK: Changing

    func setPowered(_ isPowered: Bool) {
        guard let client, let adapter = state.adapter, isPowered != state.isPowered else { return }
        state.isPowered = isPowered
        Task {
            do {
                try await client.setPowered(isPowered, adapter: adapter)
            } catch {
                problem = "Bluetooth couldn't be turned \(isPowered ? "on" : "off"): \(error)"
            }
            await refresh()
            if isPowered, isShown {
                await look(true)
            }
        }
    }

    /// Connects a paired device that isn't, and lets go of one that is.
    func toggle(_ device: BluetoothDevice) {
        change(device, "\(device.title) couldn't be \(device.isConnected ? "disconnected" : "connected")") { client in
            try await client.setConnected(!device.isConnected, device: device.path)
        }
    }

    func forget(_ device: BluetoothDevice) {
        guard let adapter = state.adapter else { return }
        change(device, "\(device.title) couldn't be forgotten") { client in
            try await client.forget(device.path, adapter: adapter)
        }
    }

    private func change(_ device: BluetoothDevice, _ failure: String, _ change: @escaping (BluetoothClient) async throws -> Void) {
        guard let client, !busy.contains(device.id) else { return }
        busy.insert(device.id)
        Task {
            do {
                try await change(client)
            } catch {
                problem = "\(failure): \(error)"
            }
            busy.remove(device.id)
            await refresh()
        }
    }

    // MARK: Pairing

    func pair(_ device: BluetoothDevice) {
        guard let client, pairing == nil else { return }
        pairing = device
        Task {
            do {
                try await client.pair(device.path)
            } catch {
                // Stopping it here isn't a problem to tell of.
                if pairing != nil {
                    problem = "\(device.title) couldn't be paired: \(error)"
                }
            }
            if pairing?.id == device.id {
                pairing = nil
                prompt = nil
            }
            await refresh()
        }
    }

    func answer(_ answer: BluetoothPairingAnswer) {
        guard let client, let prompt else { return }
        self.prompt = nil
        Task { await client.answer(prompt, answer) }
    }

    func cancelPairing() {
        guard let client, let device = pairing else { return }
        pairing = nil
        prompt = nil
        Task { await client.cancelPairing(device.path) }
    }

    /// The name of the device a prompt is about.
    func name(for prompt: BluetoothPairingPrompt) -> String {
        state.devices.first { $0.path == prompt.device }?.title ?? pairing?.title ?? "the device"
    }
}

/// Bluetooth: its switch, the paired devices to connect and forget, and
/// the ones nearby to pair with.
struct BluetoothView: View {

    let model: BluetoothModel

    var body: some View {
        let state = model.state
        Form {
            if let note = model.note {
                Section {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("bluetooth-note")
                }
            } else {
                Section {
                    Toggle("Bluetooth", isOn: isPowered)
                        .accessibilityIdentifier("bluetooth-powered")
                } footer: {
                    if state.isPowered, !state.name.isEmpty {
                        Text("Other devices see this computer as “\(state.name)” while this is open.")
                    }
                }
                if state.isPowered {
                    if let prompt = model.prompt {
                        Section("Pairing") {
                            PairingPromptView(prompt: prompt, deviceName: model.name(for: prompt), model: model)
                        }
                    }
                    Section("My Devices") {
                        if state.paired.isEmpty {
                            Text("No devices are paired.")
                                .foregroundStyle(Color.secondary)
                        }
                        ForEach(state.paired) { device in
                            PairedRow(device: device, isBusy: model.busy.contains(device.id), model: model)
                        }
                    }
                    Section {
                        if state.nearby.isEmpty {
                            Text(state.isDiscovering ? "Looking for devices…" : "No devices are nearby.")
                                .foregroundStyle(Color.secondary)
                        }
                        ForEach(state.nearby) { device in
                            NearbyRow(device: device, model: model)
                        }
                    } header: {
                        Text("Nearby Devices")
                    } footer: {
                        Text("Put a device in its pairing mode for it to show here.")
                    }
                }
            }
        }
        .navigationTitle("Bluetooth")
        .task {
            await model.appeared()
        }
        .onDisappear {
            model.disappeared()
        }
        .alert("Bluetooth", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var isPowered: Binding<Bool> {
        Binding(get: { model.state.isPowered }, set: { model.setPowered($0) })
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// A device's symbol, name and a line under it.
private struct DeviceLabel: View {

    let device: BluetoothDevice

    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.symbolName)
                .frame(width: 22)
                .foregroundStyle(device.isConnected ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.title)
                    .foregroundStyle(Color.primary)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: Metrics.minimumTarget)
    }
}

/// A paired device, to connect or let go, and to forget.
private struct PairedRow: View {

    let device: BluetoothDevice

    let isBusy: Bool

    let model: BluetoothModel

    var body: some View {
        // The buttons under the name, so both fit a phone's width.
        VStack(alignment: .trailing, spacing: 0) {
            DeviceLabel(device: device, detail: isBusy ? "Working…" : device.detail)
            HStack(spacing: 8) {
                Button(device.isConnected ? "Disconnect" : "Connect") { model.toggle(device) }
                    .accessibilityIdentifier("connect-\(device.title)")
                Button("Forget") { model.forget(device) }
                    .accessibilityIdentifier("forget-\(device.title)")
            }
            .disabled(isBusy)
            .padding(.bottom, 8)
        }
    }
}

/// A device nearby, to pair with.
private struct NearbyRow: View {

    let device: BluetoothDevice

    let model: BluetoothModel

    var body: some View {
        let isPairing = model.pairing?.id == device.id
        HStack(spacing: 12) {
            DeviceLabel(device: device, detail: isPairing ? "Pairing…" : device.detail)
            if isPairing {
                Button("Stop") { model.cancelPairing() }
                    .accessibilityIdentifier("stop-pairing")
            } else {
                Button("Pair") { model.pair(device) }
                    .disabled(model.pairing != nil)
                    .accessibilityIdentifier("pair-\(device.title)")
            }
        }
    }
}

/// What a pairing asks: a code to check or to type on the device, or one
/// to type here.
private struct PairingPromptView: View {

    let prompt: BluetoothPairingPrompt

    let deviceName: String

    let model: BluetoothModel

    @State private var text = ""

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(prompt.message(deviceName: deviceName))
                .accessibilityIdentifier("pairing-message")
            switch prompt.kind {
            case let .confirm(code), let .display(code):
                Text(code)
                    .font(.title.monospacedDigit())
                    .accessibilityIdentifier("pairing-code")
            case .enterPIN, .enterPasskey:
                TextField(prompt.kind == .enterPIN ? "PIN" : "Six digits", text: $text)
                    .focused($isFocused)
                    .onSubmit(submit)
                    .accessibilityIdentifier("pairing-text")
            case .authorize:
                EmptyView()
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    if prompt.asksForAnswer {
                        model.answer(.reject)
                    }
                    model.cancelPairing()
                }
                .accessibilityIdentifier("pairing-cancel")
                if prompt.asksForText {
                    Button("Pair", action: submit)
                        .disabled(!textIsUsable)
                        .accessibilityIdentifier("pairing-accept")
                } else if prompt.asksForAnswer {
                    Button(prompt.kind == .authorize ? "Pair" : "It Matches") { model.answer(.accept) }
                        .accessibilityIdentifier("pairing-accept")
                }
            }
        }
        .padding(.vertical, 4)
        .onAppear { isFocused = prompt.asksForText }
    }

    private var textIsUsable: Bool {
        if prompt.kind == .enterPasskey {
            return BluetoothPairingPrompt.passkey(text) != nil
        }
        return !text.isEmpty
    }

    private func submit() {
        guard textIsUsable else { return }
        model.answer(.text(text))
    }
}

#endif
