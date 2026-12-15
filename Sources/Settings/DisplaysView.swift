//
//  DisplaysView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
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
        if let displays, displays != self.displays {
            self.displays = displays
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

/// Displays: each screen, how large things are on it, and how it's turned.
struct DisplaysView: View {

    let model: DisplaysModel

    var body: some View {
        Group {
            switch model.status {
            case .connecting:
                ProgressView()
            case .unavailable:
                EmptyState("No Displays", message: "The desktop's window server didn't answer, so the screens can't be read or changed here.")
            case .ready:
                Form {
                    ForEach(model.displays) { display in
                        Section {
                            Picker("Scale", selection: scale(of: display)) {
                                ForEach(display.scales, id: \.self) { scale in
                                    Text(display.title(ofScale: scale)).tag(scale)
                                }
                            }
                            .disabled(display.scales.count < 2)
                            .accessibilityIdentifier("scale-\(display.name)")
                            Picker("Rotation", selection: rotation(of: display)) {
                                ForEach(DisplayRotation.allCases) { rotation in
                                    Text(rotation.title).tag(rotation)
                                }
                            }
                            .accessibilityIdentifier("rotation-\(display.name)")
                        } header: {
                            Text(display.title)
                        } footer: {
                            Text(display.detail)
                        }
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

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

#endif
