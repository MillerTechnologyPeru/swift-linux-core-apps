//
//  NetworkView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import SettingsCore
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// Network: the ports with a cable, the VPNs, and the proxy.
struct NetworkView: View {

    let model: NetworkModel

    let settings: SettingsModel

    private enum Sheet: Identifiable {
        case connection(String, String)
        case vpn(VPNConnection)

        var id: String {
            switch self {
            case let .connection(saved, _): saved
            case let .vpn(vpn): vpn.id
            }
        }
    }

    @State private var sheet: Sheet?

    @State private var isImporting = false

    var body: some View {
        Form {
            if model.state.hasService {
                wired
                vpns
            } else if model.hasRead {
                Section {
                    Text("NetworkManager isn't running, so there are no connections to show.")
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .accessibilityIdentifier("network-note")
                }
            }
            if settings.appearance.values[.proxyMode] != nil {
                proxy
            }
        }
        .navigationTitle("Network")
        .task { await model.start() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case let .connection(saved, title):
                ConnectionSheet(title: title, saved: saved, canForget: false, model: model) { self.sheet = nil }
            case let .vpn(vpn):
                VPNSheet(vpn: vpn, model: model) { self.sheet = nil }
            }
        }
        // Neither kind of file has a type every system knows.
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.data]) { result in
            if case let .success(file) = result {
                model.addVPN(from: file)
            }
        }
        .alert("Network", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    // MARK: Cables

    @ViewBuilder
    private var wired: some View {
        if !model.state.wired.isEmpty {
            Section("Wired") {
                ForEach(model.state.wired) { device in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.state.wired.count == 1 ? "Wired Network" : "Wired Network (\(device.interface))")
                            Text(device.detail)
                                .font(.footnote)
                                .foregroundStyle(Color.secondary)
                        }
                        Spacer(minLength: 0)
                        if let saved = device.saved {
                            Button("Details…") { sheet = .connection(saved, "Wired Network") }
                                .accessibilityIdentifier("details-\(device.interface)")
                        }
                        Toggle("", isOn: Binding(
                            get: { device.status == .connected || device.status == .connecting },
                            set: { model.setConnected($0, device) }
                        ))
                        .labelsHidden()
                        .disabled(device.status == .unplugged || model.isBusy)
                        .accessibilityIdentifier("wired-\(device.interface)")
                    }
                    .frame(minHeight: Metrics.minimumTarget + 8)
                }
            }
        }
    }

    // MARK: VPNs

    private var vpns: some View {
        Section {
            ForEach(model.state.vpns) { vpn in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vpn.name)
                        Text(vpn.detail)
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Details…") { sheet = .vpn(vpn) }
                        .accessibilityIdentifier("details-\(vpn.name)")
                    Toggle("", isOn: Binding(get: { vpn.status != .off }, set: { model.setConnected($0, vpn) }))
                        .labelsHidden()
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("vpn-\(vpn.name)")
                }
                .frame(minHeight: Metrics.minimumTarget + 8)
            }
            Button("Add a VPN…") { isImporting = true }
                .disabled(model.isBusy)
                .accessibilityIdentifier("add-vpn")
        } header: {
            Text("VPN")
        } footer: {
            Text("Whoever runs a VPN gives you its file: WireGuard's ends in .conf, and OpenVPN's in .ovpn.")
        }
    }

    // MARK: The proxy

    private var proxy: some View {
        let isOn = settings.appearance.values[.proxyMode] == .manual
        return Section {
            Toggle("Use a Proxy", isOn: Binding(
                get: { isOn },
                set: { settings.set(.proxyMode, to: $0 ? .manual : .none) }
            ))
            .frame(minHeight: Metrics.minimumTarget)
            .disabled(!settings.canChange)
            .accessibilityIdentifier("proxy")
            if isOn {
                ForEach(ProxyKind.allCases) { kind in
                    ProxyField(kind: kind, settings: settings)
                }
                IgnoredHostsField(settings: settings)
            }
        } header: {
            Text("Proxy")
        } footer: {
            Text("Apps go through it the next time you log in. A proxy that's left empty isn't used.")
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// Where one kind of proxy is, kept when it's finished and can be one.
private struct ProxyField: View {

    let kind: ProxyKind

    let settings: SettingsModel

    @State private var text = ""

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Text(kind.title)
                .foregroundStyle(ProxyAddress(text) == nil && !isFocused ? Color.red : Color.primary)
                .frame(width: 130, alignment: .leading)
            TextField("host:port", text: $text)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .onSubmit(save)
                .disabled(!settings.canChange)
                .accessibilityIdentifier("proxy-\(kind.rawValue)")
        }
        .frame(minHeight: Metrics.minimumTarget)
        .onAppear { text = saved.host.isEmpty ? "" : saved.text }
        .onChange(of: isFocused) { _, isFocused in
            if !isFocused { save() }
        }
    }

    private var saved: ProxyAddress {
        let values = settings.appearance.values
        return ProxyAddress(host: values[kind.host] ?? "", port: values[kind.port] ?? 0)
    }

    private func save() {
        guard let address = ProxyAddress(text), address != saved, !(address.host.isEmpty && saved.host.isEmpty) else { return }
        settings.set(kind.host, to: address.host)
        if !address.host.isEmpty {
            settings.set(kind.port, to: address.port)
        }
    }
}

private struct IgnoredHostsField: View {

    let settings: SettingsModel

    @State private var text = ""

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Text("None For")
                .frame(width: 130, alignment: .leading)
            TextField("localhost, example.com", text: $text)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .onSubmit(save)
                .disabled(!settings.canChange)
                .accessibilityIdentifier("proxy-ignored")
        }
        .frame(minHeight: Metrics.minimumTarget)
        .onAppear { text = (settings.appearance.values[.proxyIgnoredHosts] ?? []).joined(separator: ", ") }
        .onChange(of: isFocused) { _, isFocused in
            if !isFocused { save() }
        }
    }

    private func save() {
        let hosts = IPSettings.items(text)
        guard hosts != settings.appearance.values[.proxyIgnoredHosts] else { return }
        settings.set(.proxyIgnoredHosts, to: hosts)
    }
}

// MARK: - A VPN

/// A VPN's connection, and the account it's logged in to with.
private struct VPNSheet: View {

    let vpn: VPNConnection

    let model: NetworkModel

    let done: () -> Void

    @State private var isLoggingIn = false

    @State private var name = ""

    @State private var password = ""

    var body: some View {
        Group {
            if isLoggingIn {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Account for \(vpn.name)")
                        .font(.headline)
                    TextField("Name", text: $name)
                        .accessibilityIdentifier("vpn-name")
                    SecureField("Password", text: $password)
                        .accessibilityIdentifier("vpn-password")
                    HStack {
                        Spacer()
                        Button("Cancel") { isLoggingIn = false }
                        Button("Save") {
                            model.setAccount(name: name, password: password, of: vpn)
                            done()
                        }
                        .disabled(name.isEmpty || password.isEmpty)
                        .accessibilityIdentifier("vpn-account-done")
                    }
                }
                .padding(Metrics.screenPadding)
                .frame(minWidth: 320)
                .task { await readName() }
            } else {
                ConnectionSheet(
                    title: vpn.name, saved: vpn.id, canForget: true, model: model,
                    logIn: vpn.hasAccount ? { isLoggingIn = true } : nil, done: done
                )
            }
        }
    }

    private func readName() async {
        name = await model.accountName(of: vpn)
    }
}

#endif
