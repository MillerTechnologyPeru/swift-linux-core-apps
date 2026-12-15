//
//  NetworkModel.swift
//  CoreApps
//

#if Native || Apple

import Foundation
import Observation
import SettingsCore

/// What Settings knows of the computer's network ports, VPNs and hotspot,
/// kept in step with NetworkManager.
@Observable
final class NetworkModel {

    private(set) var state = NetworkState()

    private(set) var hasRead = false

    /// Whether something's being changed that takes a while.
    private(set) var isBusy = false

    var problem: String?

    @ObservationIgnored private var client: NetworkClient?

    @ObservationIgnored private var hasStarted = false

    @ObservationIgnored private var following: Task<Void, Never>?

    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        guard let client = try? await NetworkClient.connect() else {
            hasRead = true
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
        let state = await client.read()
        if state != self.state { self.state = state }
        hasRead = true
    }

    /// Makes a change, and says why when it didn't happen.
    ///
    /// - Parameter notJoined: What to say when NetworkManager tried and
    ///   gave up, which has no reason with it.
    private func change(
        notJoined: String = "It couldn't connect.",
        _ make: @escaping @Sendable (NetworkClient) async throws -> Void
    ) {
        guard let client, !isBusy else { return }
        isBusy = true
        Task {
            do {
                try await make(client)
            } catch SystemChangeFailure.cancelled {
            } catch WiFiFailure.notJoined {
                problem = notJoined
            } catch {
                problem = "\(error)"
            }
            isBusy = false
            await refresh()
        }
    }

    func setConnected(_ isConnected: Bool, _ device: WiredDevice) {
        change(notJoined: "The network didn't answer. It may need an address set by hand.") {
            try await $0.setConnected(isConnected, device)
        }
    }

    func setConnected(_ isConnected: Bool, _ vpn: VPNConnection) {
        change(notJoined: "\(vpn.name) didn't connect." + (vpn.hasAccount ? " Its name or password may be wrong." : "")) {
            try await $0.setConnected(isConnected, vpn)
        }
    }

    func addVPN(from file: URL) {
        change { try await $0.addVPN(from: file) }
    }

    func setAccount(name: String, password: String, of vpn: VPNConnection) {
        change { try await $0.setAccount(name: name, password: password, of: vpn) }
    }

    func accountName(of vpn: VPNConnection) async -> String {
        await client?.accountName(of: vpn) ?? ""
    }

    func forget(_ saved: String) {
        change { try await $0.forget(saved) }
    }

    func options(of saved: String) async -> ConnectionOptions? {
        await client?.options(of: saved)
    }

    func details(of saved: String) async -> ConnectionDetails? {
        await client?.details(of: saved)
    }

    func setOptions(_ options: ConnectionOptions, of saved: String) {
        change { try await $0.setOptions(options, of: saved) }
    }

    func password(of saved: String) async -> String? {
        try? await client?.password(of: saved)
    }

    /// A saved network for others to join, or `nil` with nothing to show:
    /// the user may have been asked for their password, and not given it.
    func shareText(name: String, saved: String) async -> String? {
        guard let client else { return nil }
        do {
            return WiFiNetwork.shareText(name: name, password: try await client.password(of: saved))
        } catch SystemChangeFailure.cancelled {
        } catch {
            problem = "\(error)"
        }
        return nil
    }

    func joinHidden(name: String, security: WiFiNetwork.Security, password: String?) {
        guard let device = state.wifiDevice else { return }
        change(notJoined: "\(name) couldn't be joined. It may be out of range, or its name or password may be wrong.") {
            try await $0.joinHidden(name: name, security: security, password: password, device: device)
        }
    }

    func startHotspot(name: String, password: String) {
        guard let hotspot = state.hotspot else { return }
        change(notJoined: "The hotspot couldn't be turned on.") {
            try await $0.startHotspot(hotspot, name: name, password: password)
        }
    }

    func stopHotspot() {
        guard let hotspot = state.hotspot else { return }
        change { try await $0.stopHotspot(hotspot) }
    }
}

#endif
