//
//  SecureShellView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import Observation
import SettingsCore

/// Whether the computer's Secure Shell server is on.
@Observable
final class SecureShellModel {

    /// `nil` where there's no server to turn on.
    private(set) var isOn: Bool?

    private(set) var isChanging = false

    private(set) var hasRead = false

    var problem: String?

    @ObservationIgnored private var client: SecureShellClient?

    /// Reads it each time the pane is shown: systemd tells of changes only
    /// to who subscribes to all of them.
    func start() async {
        if client == nil {
            client = try? await SecureShellClient.connect()
        }
        isOn = await client?.read()
        hasRead = true
    }

    func set(_ isOn: Bool) {
        guard let client, !isChanging else { return }
        self.isOn = isOn
        isChanging = true
        Task {
            do {
                try await client.set(isOn)
            } catch SystemChangeFailure.cancelled {
            } catch {
                problem = "\(error)"
            }
            self.isOn = await client.read()
            isChanging = false
        }
    }
}

/// Secure Shell: whether people can log in over the network, and how.
struct SecureShellView: View {

    let model: SecureShellModel

    var body: some View {
        Form {
            if let isOn = model.isOn {
                Section {
                    Toggle("Secure Shell", isOn: Binding(get: { isOn }, set: { model.set($0) }))
                        .frame(minHeight: Metrics.minimumTarget)
                        .disabled(model.isChanging)
                        .accessibilityIdentifier("secure-shell")
                } footer: {
                    Text("Anyone with an account and its password or a key can log in to this computer from another, and use it as if they were here. Turn it on only with good passwords, on a network you trust.")
                }
                if isOn {
                    Section {
                        Text(command)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: Metrics.minimumTarget)
                            .accessibilityIdentifier("ssh-command")
                    } header: {
                        Text("From Another Computer")
                    } footer: {
                        Text("Type this in its terminal.")
                    }
                }
            } else if model.hasRead {
                Section {
                    Text("This system has no Secure Shell server that Settings can turn on. That takes OpenSSH, run by systemd or sshctl.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("ssh-note")
                }
            }
        }
        .navigationTitle("Secure Shell")
        .task { await model.start() }
        .alert("Couldn't Change That", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var command: String {
        let host = ComputerNameClient.hostname() ?? "computer"
        return "ssh " + NSUserName() + "@" + (host.contains(".") ? host : host + ".local")
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

#endif
