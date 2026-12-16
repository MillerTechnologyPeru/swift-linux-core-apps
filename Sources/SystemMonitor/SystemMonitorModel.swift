//
//  SystemMonitorModel.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import Foundation
import Observation
import SystemMonitorCore

/// How busy the computer is, looked at every two seconds while the window's
/// open, and the last two minutes of it.
@Observable
final class SystemMonitorModel {

    /// The seconds between two looks.
    nonisolated static let interval = 2.0

    /// Nothing before the second look: it takes two to tell.
    private(set) var use: SystemUse?

    private(set) var processor = History()

    private(set) var memory = History()

    private(set) var reading = History()

    private(set) var writing = History()

    private(set) var receiving = History()

    private(set) var sending = History()

    private(set) var processes: [ProcessUse] = []

    /// Why a process wasn't ended.
    var problem: String?

    let control = ProcessControl()

    let isSupported = ProcFiles().isSupported

    private struct Look: Sendable {
        var system: SystemSample
        var processes: [ProcessSample]
    }

    @ObservationIgnored private var last: Look?

    @ObservationIgnored private var userNames: [UInt32: String] = [:]

    /// Looks at the system for as long as the task runs.
    func follow() async {
        guard isSupported else { return }
        while !Task.isCancelled {
            let look = await Task.detached(priority: .utility) { () -> Look? in
                let files = ProcFiles()
                return files.sample(at: ProcessInfo.processInfo.systemUptime).map { Look(system: $0, processes: files.processes()) }
            }.value
            if let look { add(look) }
            // The first figures need a second look, which needn't wait long.
            try? await Task.sleep(for: .seconds(use == nil ? 0.5 : Self.interval))
        }
    }

    private func add(_ look: Look) {
        defer { last = look }
        guard let last else { return }
        let use = SystemUse(from: last.system, to: look.system)
        processor.append(use.processor)
        memory.append(use.memory.fraction)
        reading.append(use.disk.incoming)
        writing.append(use.disk.outgoing)
        receiving.append(use.network.incoming)
        sending.append(use.network.outgoing)
        processes = ProcessList.use(
            from: last.processes, to: look.processes, seconds: look.system.time - last.system.time,
            ticksPerSecond: SystemFacts.ticksPerSecond
        )
        self.use = use
    }

    func userName(_ user: UInt32) -> String {
        if let name = userNames[user] { return name }
        let name = SystemFacts.userName(user)
        userNames[user] = name
        return name
    }

    func end(_ process: ProcessSample, force: Bool) {
        do {
            try control.end(process, force: force)
        } catch ProcessControl.Failure.gone {
            // It ended by itself, which is what was asked for.
        } catch {
            problem = "“\(process.name)” wasn't ended. \(error.localizedDescription)"
        }
    }
}

#endif
