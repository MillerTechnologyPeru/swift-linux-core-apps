//
//  AboutView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation
import Observation
import SettingsCore

/// What Settings knows of the computer: its name, which can be changed,
/// and its system and hardware.
@Observable
final class AboutModel {

    /// The computer's name now.
    private(set) var name = ""

    private(set) var computer = ComputerDescription()

    private(set) var isRenaming = false

    /// Why the last rename didn't happen.
    var problem: String?

    @ObservationIgnored private let client = ComputerNameClient()

    @ObservationIgnored private var hasStarted = false

    /// Whether hostname1 is there to rename the computer.
    private(set) var canRename = false

    /// Reads the name and the computer. Once.
    func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        async let computer = Task.detached(priority: .utility) { ComputerDescription.read() }.value
        canRename = await client.canRename()
        name = await client.read()
        self.computer = await computer
        updater = await Task.detached(priority: .utility) {
            Applications.installed().first { $0.file.lastPathComponent == "org.pureswift.software.desktop" }
        }.value
    }

    /// Software, where it's installed: it updates the apps.
    private(set) var updater: Application?

    func openUpdater() {
        guard let updater else { return }
        do {
            try Applications.launch(updater)
        } catch {
            problem = "Software didn't open: \(error.localizedDescription)"
        }
    }

    /// Renames the computer, unless the name is the one it has or one it
    /// can't take.
    func rename(to text: String) {
        let newName = text.trimmingCharacters(in: .whitespaces)
        guard !isRenaming, newName != name else { return }
        if let problem = ComputerNameClient.problem(with: newName) {
            self.problem = problem.description
            return
        }
        isRenaming = true
        let old = name
        name = newName
        Task {
            do {
                try await client.rename(to: newName)
                name = await client.read()
            } catch {
                name = old
                problem = "The computer couldn't be renamed: \(error)"
            }
            isRenaming = false
        }
    }
}

/// About: the computer's name, to change, then what it is and runs.
struct AboutView: View {

    let model: AboutModel

    @State private var text = ""

    @FocusState private var isEditing: Bool

    var body: some View {
        let computer = model.computer
        Form {
            Section {
                HStack {
                    Text("Name")
                    TextField("Name", text: $text)
                        .multilineTextAlignment(.trailing)
                        .focused($isEditing)
                        .onSubmit(commit)
                        .disabled(!model.canRename || model.isRenaming)
                        .accessibilityIdentifier("computer-name")
                }
                .frame(minHeight: Metrics.minimumTarget)
            } footer: {
                if model.canRename {
                    Text("Other devices on the network and over Bluetooth see this computer by its name.")
                } else {
                    Text("This computer can't be renamed here.")
                }
            }
            Section("System") {
                if let system = computer.system {
                    InfoRow(title: "System", value: system)
                }
                if let build = computer.build {
                    InfoRow(title: "Build", value: build)
                }
                if let kernel = computer.kernel {
                    InfoRow(title: "Kernel", value: kernel)
                }
                if model.updater != nil {
                    Button("Software Update…") { model.openUpdater() }
                        .accessibilityIdentifier("software-update")
                }
            }
            Section("Hardware") {
                if let model = computer.model {
                    InfoRow(title: "Model", value: model)
                }
                if let processor = computer.processor {
                    InfoRow(title: "Processor", value: processor.description)
                }
                if let memory = computer.memory {
                    InfoRow(title: "Memory", value: ComputerDescription.format(memory: memory))
                }
            }
            if !computer.volumes.isEmpty {
                Section("Storage") {
                    ForEach(computer.volumes, id: \.path) { volume in
                        InfoRow(title: volume.title, value: volume.description)
                    }
                }
            }
        }
        .navigationTitle("About")
        .task {
            await model.start()
        }
        .onAppear { text = model.name }
        .onChange(of: model.name) { _, name in text = name }
        .onChange(of: isEditing) { _, isEditing in
            if !isEditing {
                commit()
            }
        }
        .alert("Couldn't Do That", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    /// Return, or leaving the field, renames; a name that can't be taken
    /// is put back.
    private func commit() {
        model.rename(to: text)
        text = model.name
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

/// A fact about the computer, its name at the left and the value at the
/// right.
struct InfoRow: View {

    let title: String

    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
            Spacer(minLength: 0)
            Text(value)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: Metrics.minimumTarget)
        .accessibilityIdentifier("about-\(title.lowercased())")
    }
}


#endif
