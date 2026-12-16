//
//  FileJobs.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation

/// A change to files being made in the background.
struct FileJob: Identifiable {

    let id = UUID()

    /// What it does: "Copying 3 items".
    let title: String

    let progress = FileProgress()

    /// How far it had got when last looked at.
    var state = FileProgress.State()

    /// Whether it has taken long enough to be worth showing.
    var isShown = false

    var isStopping = false
}

/// The changes being made in the background. They're apart from the model
/// for the folders not to be read again each time one gets further.
@MainActor
final class FileJobs: ObservableObject {

    @Published private(set) var jobs: [FileJob] = []

    /// Looks at how far they've got, while there are any.
    private var looking: Task<Void, Never>?

    /// Does something in the background, shown until it's done if it takes
    /// a while.
    func run<Value: Sendable>(_ title: String, _ body: @escaping @Sendable (FileProgress) throws -> Value) async throws -> Value {
        let job = FileJob(title: title)
        jobs.append(job)
        look()
        defer { jobs.removeAll { $0.id == job.id } }
        let progress = job.progress
        return try await BackgroundWork.run { try body(progress) }
    }

    func stop(_ job: FileJob) {
        job.progress.cancel()
        guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        jobs[index].isStopping = true
    }

    private func look() {
        guard looking == nil else { return }
        looking = Task {
            while !jobs.isEmpty {
                let known = Set(jobs.map(\.id))
                try? await Task.sleep(nanoseconds: 300_000_000)
                for index in jobs.indices where known.contains(jobs[index].id) {
                    let state = jobs[index].progress.state
                    if jobs[index].state != state { jobs[index].state = state }
                    if !jobs[index].isShown { jobs[index].isShown = true }
                }
            }
            looking = nil
        }
    }
}

/// How far the changes being made have got, each with a button to stop it.
/// It takes no space when there are none.
struct FileJobsBar: View {

    @ObservedObject var jobs: FileJobs

    var body: some View {
        let shown = jobs.jobs.filter(\.isShown)
        if !shown.isEmpty {
            VStack(spacing: 0) {
                Divider()
                ForEach(shown) { job in
                    row(job)
                }
            }
            .background(Color.secondary.opacity(0.12))
        }
    }

    private func row(_ job: FileJob) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(job.title)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(amount(job))
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                }
                .font(.footnote)
                if let fraction = job.state.fraction {
                    ProgressView(value: fraction)
                }
            }
            if job.state.fraction == nil {
                ProgressView()
            }
            Button("Stop") { jobs.stop(job) }
                .disabled(job.isStopping)
                .accessibilityLabel("Stop \(job.title)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func amount(_ job: FileJob) -> String {
        let state = job.state
        if job.isStopping { return "Stopping…" }
        if state.totalBytes > 0 {
            return "\(ByteCount.format(min(state.bytes, state.totalBytes))) of \(ByteCount.format(state.totalBytes))"
        }
        if state.totalItems > 1 { return "\(state.items) of \(state.totalItems)" }
        return ""
    }
}

#endif
