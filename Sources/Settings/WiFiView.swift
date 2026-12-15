//
//  WiFiView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Observation
import SettingsCore

/// What Settings knows of the computer's Wi-Fi, kept in step with
/// NetworkManager.
@Observable
final class WiFiModel {

    private(set) var state = WiFiState()

    /// Whether NetworkManager has been asked yet.
    private(set) var hasRead = false

    /// Whether there's a system bus to ask.
    private(set) var hasBus = true

    /// The name of the network being joined.
    private(set) var joining: String?

    /// The network a password is being asked for.
    var asking: WiFiNetwork?

    /// Why the last change didn't happen.
    var problem: String?

    @ObservationIgnored private var client: WiFiClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    /// Connects to the system bus, reads Wi-Fi, and follows it from then
    /// on. Once.
    func start() async {
        guard !hasStarted else {
            await client?.scan()
            return
        }
        hasStarted = true
        guard let client = try? await WiFiClient.connect() else {
            hasBus = false
            hasRead = true
            return
        }
        self.client = client
        let changes = await client.changes()
        await refresh()
        await client.scan()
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
        hasRead = true
    }

    var note: String? {
        if !hasBus {
            return "There's no system bus, so there's no Wi-Fi to show here."
        }
        return hasRead ? state.note : nil
    }

    func setEnabled(_ isEnabled: Bool) {
        guard let client, isEnabled != state.isEnabled else { return }
        state.isEnabled = isEnabled
        Task {
            do {
                try await client.setEnabled(isEnabled)
            } catch {
                problem = "Wi-Fi couldn't be turned \(isEnabled ? "on" : "off"): \(error)"
            }
            await refresh()
            if isEnabled {
                await client.scan()
            }
        }
    }

    /// Joins a network, asking for its password first when it needs one.
    func choose(_ network: WiFiNetwork) {
        guard !network.isActive, joining == nil else { return }
        if !network.canJoin {
            problem = "\(network.ssid) asks for more than a password, which Settings can't give yet."
        } else if network.needsPassword {
            asking = network
        } else {
            join(network, password: nil)
        }
    }

    func join(_ network: WiFiNetwork, password: String?) {
        guard let client, joining == nil else { return }
        joining = network.ssid
        Task {
            do {
                try await client.join(network, password: password)
            } catch WiFiFailure.notJoined {
                problem = password == nil
                    ? "\(network.ssid) couldn't be joined."
                    : "\(network.ssid) couldn't be joined. The password may be wrong."
            } catch {
                problem = "\(network.ssid) couldn't be joined: \(error)"
            }
            joining = nil
            await refresh()
        }
    }

    func leave(_ network: WiFiNetwork) {
        run("\(network.ssid) couldn't be left") { try await $0.leave(network) }
    }

    func forget(_ network: WiFiNetwork) {
        run("\(network.ssid) couldn't be forgotten") { try await $0.forget(network) }
    }

    private func run(_ failure: String, _ change: @escaping (WiFiClient) async throws -> Void) {
        guard let client else { return }
        Task {
            do {
                try await change(client)
            } catch {
                problem = "\(failure): \(error)"
            }
            await refresh()
        }
    }
}

/// Wi-Fi: its switch, and the networks in range to join, leave and forget.
struct WiFiView: View {

    let model: WiFiModel

    /// The hotspot, and what's saved for each network.
    let network: NetworkModel

    private enum Sheet: Identifiable {
        case details(WiFiNetwork)
        case share(name: String, text: String)
        case hidden
        case hotspot(name: String, password: String)

        var id: String {
            switch self {
            case let .details(network): "details-" + network.ssid
            case let .share(name, _): "share-" + name
            case .hidden: "hidden"
            case .hotspot: "hotspot"
            }
        }
    }

    @State private var sheet: Sheet?

    var body: some View {
        let state = model.state
        Form {
            if let note = model.note {
                Section {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("wifi-note")
                }
            } else {
                Section {
                    Toggle("Wi-Fi", isOn: isEnabled)
                        .accessibilityIdentifier("wifi-enabled")
                }
                if state.isEnabled, let hotspot = network.state.hotspot {
                    self.hotspot(hotspot)
                }
                if state.isEnabled, network.state.hotspot?.isOn != true {
                    Section {
                        if state.networks.isEmpty {
                            Text(model.hasRead ? "Looking for networks…" : "")
                                .foregroundStyle(Color.secondary)
                        }
                        ForEach(state.networks) { network in
                            NetworkRow(network: network, isJoining: model.joining == network.ssid, model: model) {
                                sheet = .details(network)
                            } share: {
                                share(network.ssid, network.saved)
                            }
                        }
                        if network.state.wifiDevice != nil {
                            Button("Join Another Network…") { sheet = .hidden }
                                .disabled(network.isBusy)
                                .accessibilityIdentifier("join-hidden")
                        }
                    } header: {
                        Text("Networks")
                    } footer: {
                        Text("Choose a network to join it. A network that's been joined is saved with its password, and joined again when it's in range.")
                    }
                }
            }
        }
        .navigationTitle("Wi-Fi")
        .task {
            await model.start()
            await network.start()
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case let .details(chosen):
                ConnectionSheet(title: chosen.ssid, saved: chosen.saved ?? "/", canForget: false, model: network) { self.sheet = nil }
            case let .share(name, text):
                ShareNetworkSheet(name: name, text: text) { self.sheet = nil }
            case .hidden:
                HiddenNetworkSheet { joined in
                    self.sheet = nil
                    if let joined {
                        network.joinHidden(name: joined.name, security: joined.security, password: joined.password)
                    }
                }
            case let .hotspot(name, password):
                HotspotSheet(leaves: state.networks.first(where: \.isActive)?.ssid, name: name, password: password) { chosen in
                    self.sheet = nil
                    if let chosen {
                        network.startHotspot(name: chosen.name, password: chosen.password)
                    }
                }
            }
        }
        .sheet(item: asking) { network in
            WiFiPasswordSheet(network: network) { password in
                model.asking = nil
                if let password {
                    model.join(network, password: password)
                }
            }
        }
        .alert("Wi-Fi", isPresented: problemIsShown) {
            Button("OK") {
                model.problem = nil
                network.problem = nil
            }
        } message: {
            Text(model.problem ?? network.problem ?? "")
        }
    }

    private func hotspot(_ hotspot: Hotspot) -> some View {
        Section {
            Toggle("Hotspot", isOn: Binding(get: { hotspot.isOn }, set: { isOn in
                if isOn {
                    ask(hotspot)
                } else {
                    network.stopHotspot()
                }
            }))
            .frame(minHeight: Metrics.minimumTarget)
            .disabled(network.isBusy)
            .accessibilityIdentifier("hotspot")
            if hotspot.isOn {
                InfoRow(title: "Name", value: hotspot.name)
                Button("Share…") { share(hotspot.name, hotspot.saved) }
                    .accessibilityIdentifier("share-hotspot")
            }
        } footer: {
            Text(hotspot.isOn
                ? "This computer is a Wi-Fi network of its own, so it isn't on another."
                : "Others nearby can use this computer's connection.")
        }
    }

    /// Asks what the hotspot's called, with what it was the last time.
    private func ask(_ hotspot: Hotspot) {
        Task {
            var password = Hotspot.newPassword()
            if let saved = hotspot.saved, let old = await network.password(of: saved) { password = old }
            let name = hotspot.name.isEmpty ? ComputerNameClient.hostname() ?? "Hotspot" : hotspot.name
            sheet = .hotspot(name: name, password: password)
        }
    }

    private func share(_ name: String, _ saved: String?) {
        guard let saved else { return }
        Task {
            if let text = await network.shareText(name: name, saved: saved) {
                sheet = .share(name: name, text: text)
            }
        }
    }

    private var isEnabled: Binding<Bool> {
        Binding(get: { model.state.isEnabled }, set: { model.setEnabled($0) })
    }

    private var asking: Binding<WiFiNetwork?> {
        Binding(get: { model.asking }, set: { model.asking = $0 })
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil || network.problem != nil }, set: { isShown in
            if !isShown {
                model.problem = nil
                network.problem = nil
            }
        })
    }
}

/// A network: its name and what it is, to join when it's chosen, with
/// leaving and forgetting beside it.
private struct NetworkRow: View {

    let network: WiFiNetwork

    let isJoining: Bool

    let model: WiFiModel

    let details: () -> Void

    let share: () -> Void

    var body: some View {
        // The buttons under the name, so both fit a phone's width.
        VStack(alignment: .trailing, spacing: 0) {
            Button {
                model.choose(network)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: network.isActive ? "checkmark" : "wifi")
                        .frame(width: 22)
                        .foregroundStyle(network.isActive ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(network.ssid)
                            .foregroundStyle(Color.primary)
                        Text(isJoining ? "Joining…" : network.detail)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer(minLength: 0)
                    if network.isSecured {
                        Image(systemName: "lock")
                            .foregroundStyle(Color.secondary)
                    }
                }
                .frame(minHeight: Metrics.minimumTarget)
                .contentShape(Rectangle())
            }
            .plainButton()
            .accessibilityIdentifier("network-\(network.ssid)")
            if network.isActive || network.saved != nil {
                HStack(spacing: 8) {
                    if network.isActive {
                        Button("Leave") { model.leave(network) }
                            .accessibilityIdentifier("leave-\(network.ssid)")
                    }
                    if network.saved != nil {
                        Button("Details…", action: details)
                            .accessibilityIdentifier("details-\(network.ssid)")
                        if network.security != .other {
                            Button("Share…", action: share)
                                .accessibilityIdentifier("share-\(network.ssid)")
                        }
                        Button("Forget") { model.forget(network) }
                            .accessibilityIdentifier("forget-\(network.ssid)")
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }
}

/// Asks for a network's password.
private struct WiFiPasswordSheet: View {

    let network: WiFiNetwork

    /// Called with the password, or nil when the user changed their mind.
    let done: (String?) -> Void

    @State private var password = ""

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Join \(network.ssid)")
                .font(.headline)
            Text("This network needs a password.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            SecureField("Password", text: $password)
                .focused($isFocused)
                .onSubmit(join)
                .accessibilityIdentifier("wifi-password")
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }
                Button("Join", action: join)
                    .disabled(!isLongEnough)
                    .accessibilityIdentifier("wifi-join")
            }
        }
        .padding(Metrics.screenPadding)
        .frame(minWidth: 300)
        .onAppear { isFocused = true }
    }

    /// WPA passwords are 8 characters or more.
    private var isLongEnough: Bool {
        password.count >= 8
    }

    private func join() {
        guard isLongEnough else { return }
        done(password)
    }
}

#endif
