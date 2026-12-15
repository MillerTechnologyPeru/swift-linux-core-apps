//
//  WiFiSheets.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import Foundation
import SettingsCore

/// Joins a network that doesn't say its name.
struct HiddenNetworkSheet: View {

    /// Called with the network, or nil when the user changed their mind.
    let done: ((name: String, security: WiFiNetwork.Security, password: String?)?) -> Void

    @State private var name = ""

    @State private var security = WiFiNetwork.Security.password

    @State private var password = ""

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Join Another Network")
                .font(.headline)
            Text("For a network that hides its name. Type it just as it is, capitals and all.")
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            TextField("Name", text: $name)
                .focused($isFocused)
                .accessibilityIdentifier("hidden-name")
            Picker("Security", selection: $security) {
                Text("WPA or WPA2").tag(WiFiNetwork.Security.password)
                Text("WPA3").tag(WiFiNetwork.Security.sae)
                Text("None").tag(WiFiNetwork.Security.open)
            }
            .accessibilityIdentifier("hidden-security")
            if security != .open {
                SecureField("Password", text: $password)
                    .accessibilityIdentifier("hidden-password")
            }
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }
                Button("Join") { done((name, security, security == .open ? nil : password)) }
                    .disabled(name.isEmpty || name.utf8.count > 32 || (security != .open && password.count < 8))
                    .accessibilityIdentifier("hidden-join")
            }
        }
        .padding(Metrics.screenPadding)
        .frame(minWidth: 320)
        .onAppear { isFocused = true }
    }
}

/// Names the hotspot and gives it a password, before it's turned on.
struct HotspotSheet: View {

    /// Whether turning it on leaves the network the computer's on.
    let leaves: String?

    @State var name: String

    @State var password: String

    /// Called with the name and the password, or nil.
    let done: ((name: String, password: String)?) -> Void

    var body: some View {
        let problem = Hotspot.problem(name: name, password: password)
        VStack(alignment: .leading, spacing: 14) {
            Text("Turn On a Hotspot")
                .font(.headline)
            Text("Phones and computers nearby can use this computer's connection."
                + (leaves.map { " It leaves \($0) meanwhile, so it needs another, such as a cable." } ?? ""))
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            TextField("Name", text: $name)
                .accessibilityIdentifier("hotspot-name")
            // Shown, as it's for telling others.
            TextField("Password", text: $password)
                .accessibilityIdentifier("hotspot-password")
            Text(problem ?? " ")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
            HStack {
                Spacer()
                Button("Cancel") { done(nil) }
                Button("Turn On") { done((name, password)) }
                    .disabled(problem != nil)
                    .accessibilityIdentifier("hotspot-done")
            }
        }
        .padding(Metrics.screenPadding)
        .frame(minWidth: 320)
    }
}

/// A network as a code for a phone's camera.
struct ShareNetworkSheet: View {

    let name: String

    let text: String

    let done: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("Join \(name)")
                .font(.headline)
            if let code = QRCode(text) {
                QRCodeShape(code: code)
                    .fill(Color.black)
                    .frame(width: 220, height: 220)
                    // The light edge a reader needs, dark desktop or not.
                    .padding(24)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("qr-code")
            }
            Text("Point a phone's camera at this to join. It has the network's password in it.")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
            Button("Done", action: done)
                .accessibilityIdentifier("share-done")
        }
        .padding(Metrics.screenPadding)
        .frame(width: 320)
    }
}

/// A code's dark modules, each row's neighbors as one rectangle so there
/// are no seams between them.
private nonisolated struct QRCodeShape: Shape {

    let code: QRCode

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let side = min(rect.width, rect.height) / CGFloat(code.size)
        for y in 0..<code.size {
            var x = 0
            while x < code.size {
                let start = x
                while x < code.size, code.isDark(x, y) { x += 1 }
                if x > start {
                    path.addRect(CGRect(
                        x: rect.minX + CGFloat(start) * side, y: rect.minY + CGFloat(y) * side,
                        width: CGFloat(x - start) * side, height: side
                    ))
                }
                x += 1
            }
        }
        return path
    }
}

#endif
