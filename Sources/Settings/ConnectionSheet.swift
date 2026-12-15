//
//  ConnectionSheet.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import SettingsCore

/// A saved connection: what it has while it's up, and what the user
/// chooses for it.
struct ConnectionSheet: View {

    let title: String

    /// Its object path.
    let saved: String

    let canForget: Bool

    let model: NetworkModel

    /// Asks for the account it needs, if it needs one.
    var logIn: (() -> Void)?

    let done: () -> Void

    @State private var details: ConnectionDetails?

    /// As it's saved, and as it's being changed.
    @State private var original: ConnectionOptions?

    @State private var options = ConnectionOptions()

    @State private var ipv4 = IPFields()

    @State private var ipv6 = IPFields()

    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let details { facts(details) }
                if original != nil {
                    Section {
                        Toggle("Connect Automatically", isOn: $options.joinsAutomatically)
                            .frame(minHeight: Metrics.minimumTarget)
                            .accessibilityIdentifier("connection-automatic")
                        Toggle("Limited Data", isOn: $options.isLimited)
                            .frame(minHeight: Metrics.minimumTarget)
                            .accessibilityIdentifier("connection-limited")
                        if let logIn {
                            Button("Name and Password…", action: logIn)
                                .accessibilityIdentifier("connection-account")
                        }
                    } footer: {
                        Text("With limited data, updates and the like wait for another network.")
                    }
                    addresses("IPv4", $ipv4, example: "192.168.1.10/24")
                    addresses("IPv6", $ipv6, example: "fd00::10/64")
                }
                if canForget {
                    Section {
                        Button("Remove \(title)") {
                            model.forget(saved)
                            done()
                        }
                        .accessibilityIdentifier("connection-remove")
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: done)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .accessibilityIdentifier("connection-done")
                }
            }
        }
        .task { await read() }
        .alert("These Addresses Won't Do", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private func read() async {
        details = await model.details(of: saved)
        guard original == nil, let options = await model.options(of: saved) else { return }
        self.options = options
        ipv4 = IPFields(options.ipv4)
        ipv6 = IPFields(options.ipv6)
        original = options
    }

    private func save() {
        guard let original else { return done() }
        var options = options
        do {
            options.ipv4 = try ipv4.settings(isIPv6: false)
            options.ipv6 = try ipv6.settings(isIPv6: true)
        } catch {
            problem = error.reason
            return
        }
        if options != original {
            model.setOptions(options, of: saved)
        }
        done()
    }

    private func facts(_ details: ConnectionDetails) -> some View {
        Section("Connected") {
            ForEach(details.addresses, id: \.self) { InfoRow(title: "Address", value: $0) }
            ForEach(details.gateways, id: \.self) { InfoRow(title: "Router", value: $0) }
            if !details.servers.isEmpty {
                InfoRow(title: "Name Servers", value: details.servers.joined(separator: ", "))
            }
            if let speed = details.speedTitle {
                InfoRow(title: "Speed", value: [speed, details.bandTitle].compactMap(\.self).joined(separator: " · "))
            }
            if let address = details.hardwareAddress {
                InfoRow(title: "Hardware Address", value: address)
            }
        }
    }

    private func addresses(_ title: String, _ fields: Binding<IPFields>, example: String) -> some View {
        Section(title) {
            Picker("Addresses", selection: fields.method) {
                Text("Automatic").tag(IPSettings.Method.automatic)
                Text("By Hand").tag(IPSettings.Method.manual)
                Text("Off").tag(IPSettings.Method.off)
                if case let .other(name) = fields.wrappedValue.method {
                    Text(name.capitalized).tag(IPSettings.Method.other(name))
                }
            }
            .frame(minHeight: Metrics.minimumTarget)
            .accessibilityIdentifier("method-\(title)")
            if fields.wrappedValue.method == .manual {
                field("Address", fields.addresses, example: example, identifier: "address-\(title)")
                field("Router", fields.gateway, example: "None", identifier: "gateway-\(title)")
            }
            if fields.wrappedValue.method != .off {
                field(
                    "Name Servers", fields.servers,
                    example: fields.wrappedValue.method == .automatic ? "The network's" : "None", identifier: "servers-\(title)"
                )
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, example: String, identifier: String) -> some View {
        HStack {
            Text(title)
            TextField(example, text: text)
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier(identifier)
        }
        .frame(minHeight: Metrics.minimumTarget)
    }
}

/// One kind's addresses as they're typed.
struct IPFields: Hashable {

    var method = IPSettings.Method.automatic

    var addresses = ""

    var gateway = ""

    var servers = ""

    init() { }

    init(_ settings: IPSettings) {
        method = settings.method
        addresses = settings.addresses.map(\.description).joined(separator: ", ")
        gateway = settings.gateway?.description ?? ""
        servers = settings.servers.map(\.description).joined(separator: ", ")
    }

    struct Wrong: Error {
        var reason: String
    }

    func settings(isIPv6: Bool) throws(Wrong) -> IPSettings {
        var settings = IPSettings(method: method)
        guard method != .off else { return settings }
        for item in IPSettings.items(servers) {
            guard let server = IPAddress(item) else { throw Wrong(reason: "“\(item)” isn't an address.") }
            settings.servers.append(server)
        }
        if method != .automatic {
            for item in IPSettings.items(addresses) {
                guard let range = IPRange(item) else { throw Wrong(reason: "“\(item)” isn't an address.") }
                settings.addresses.append(range)
            }
            for item in IPSettings.items(gateway) {
                guard let address = IPAddress(item) else { throw Wrong(reason: "“\(item)” isn't an address.") }
                settings.gateway = address
            }
        }
        if let problem = settings.problem(isIPv6: isIPv6) { throw Wrong(reason: problem) }
        return settings
    }
}

#endif
