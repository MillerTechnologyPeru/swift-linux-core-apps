//
//  ProcessesView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import SystemMonitorCore

/// The programs running, the busiest first, to look at and to end.
struct ProcessesView: View {

    let model: SystemMonitorModel

    @Binding var searchText: String

    @Binding var sort: ProcessSort

    /// Whether everyone's are shown, or only the user's own.
    @Binding var showsAll: Bool

    @State private var selected: ProcessSample.ID?

    /// How many are shown: the rest are found by searching.
    private static let limit = 200

    var body: some View {
        let all = ProcessList.shown(model.processes, matching: searchText, user: showsAll ? nil : model.control.user, by: sort)
        return Group {
            if model.use == nil {
                ProgressView()
                    .padding(48)
            } else if all.isEmpty {
                EmptyState("No Processes", message: "No process has “\(searchText)” in its name, its command or its number.")
            } else {
                List {
                    ForEach(all.prefix(Self.limit)) { use in
                        Button {
                            selected = use.id
                        } label: {
                            ProcessRow(use: use, user: showsAll ? model.userName(use.process.user) : nil)
                        }
                        .plainButton()
                    }
                    if all.count > Self.limit {
                        Text("\(all.count - Self.limit) more aren't shown. Search to find them.")
                            .font(.footnote)
                            .foregroundStyle(Color.secondary)
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            if let selected {
                ProcessDetailView(model: model, id: selected) { self.selected = nil }
            }
        }
    }
}

/// A process: its name, how much of a processor and of the memory it uses.
private struct ProcessRow: View {

    let use: ProcessUse

    /// Whose it is, where everyone's are shown.
    let user: String?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(use.process.name)
                    .lineLimit(1)
                Text(user.map { "\($0) · \(use.process.id.number)" } ?? "\(use.process.id.number)")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(UseText.percent(use.processor))
                    .monospacedDigit()
                Text(ByteCount.format(use.process.memory))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(minHeight: Metrics.minimumTarget - 8)
        .contentShape(Rectangle())
    }
}

/// What's known of a process, kept up while it's open, and ending it.
struct ProcessDetailView: View {

    let model: SystemMonitorModel

    let id: ProcessSample.ID

    let done: () -> Void

    @State private var isForcing = false

    var body: some View {
        let use = model.processes.first { $0.id == id }
        return NavigationStack {
            Group {
                if let use {
                    details(use)
                } else {
                    EmptyState("Not Running", message: "The process has ended.")
                }
            }
            .navigationTitle(use?.process.name ?? "Process")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                }
            }
        }
        // Over the sheet, where it's asked for.
        .alert("Couldn't End the Process", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private func details(_ use: ProcessUse) -> some View {
        let process = use.process
        let isYours = model.control.canEnd(process)
        // One that ended stays until what started it asks how it went.
        let canEnd = isYours && process.state != .ended
        return Form {
            Section {
                row("Processor", UseText.percent(use.processor))
                row("Memory", ByteCount.format(process.memory))
                row("Threads", "\(process.threads)")
                row("State", process.state.title)
            } footer: {
                Text("100% is all of one core.")
            }
            Section {
                row("Number", "\(process.id.number)")
                row("Started By", model.processes.first { $0.id.number == process.parent }?.process.name ?? "\(process.parent)")
                row("User", model.userName(process.user))
            }
            if !process.command.isEmpty {
                Section("Command") {
                    Text(process.command.joined(separator: " "))
                        .font(.footnote.monospaced())
                        .lineLimit(8)
                }
            }
            Section {
                Button("Quit") { model.end(process, force: false) }
                    .disabled(!canEnd)
                    .accessibilityIdentifier("quit")
                Button("Force Quit…", role: .destructive) { isForcing = true }
                    .disabled(!canEnd)
                    .accessibilityIdentifier("force-quit")
            } footer: {
                if !isYours {
                    Text("Only your own processes can be ended here.")
                } else if canEnd {
                    Text("Quitting asks the process to end, and lets it save first.")
                } else {
                    Text("It has ended, and goes once what started it takes note.")
                }
            }
        }
        .confirmationDialog("Force “\(process.name)” to quit?", isPresented: $isForcing, titleVisibility: .visible) {
            Button("Force Quit", role: .destructive) { model.end(process, force: true) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("It ends at once, and what it hasn't saved is lost.")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(Color.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}

#endif
