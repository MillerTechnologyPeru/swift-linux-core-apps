//
//  ProcessList.swift
//  CoreApps
//

/// A process and how much of a processor it's using.
public struct ProcessUse: Equatable, Sendable, Identifiable {

    public var process: ProcessSample

    /// How much of one processor it uses: 1 for all of one, and more for a
    /// program that keeps several busy, as `top` counts it.
    public var processor: Double

    public init(process: ProcessSample, processor: Double) {
        self.process = process
        self.processor = processor
    }

    public var id: ProcessSample.ID { process.id }
}

/// What a list of processes goes by.
public enum ProcessSort: String, CaseIterable, Hashable, Sendable, Identifiable {

    case processor
    case memory
    case name

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .processor: "Processor"
        case .memory: "Memory"
        case .name: "Name"
        }
    }
}

public enum ProcessList {

    /// What each process used between two looks at them.
    ///
    /// - Parameters:
    ///   - old: The processes before, or none at first, when nothing can be
    ///     said of any yet.
    ///   - seconds: The time between.
    ///   - ticksPerSecond: The kernel's ticks in a second.
    public static func use(
        from old: [ProcessSample], to new: [ProcessSample], seconds: Double, ticksPerSecond: Double = 100
    ) -> [ProcessUse] {
        let before = Dictionary(old.map { ($0.id, $0.ticks) }, uniquingKeysWith: { $1 })
        return new.map { process in
            guard !old.isEmpty, seconds > 0 else { return ProcessUse(process: process, processor: 0) }
            // One that wasn't there has had all of its time since.
            let ticks = process.ticks - min(process.ticks, before[process.id] ?? 0)
            return ProcessUse(process: process, processor: Double(ticks) / ticksPerSecond / seconds)
        }
    }

    /// The processes to show, in order.
    ///
    /// - Parameters:
    ///   - text: What the name, the command or the number has in it.
    ///   - user: Whose, or everyone's.
    public static func shown(
        _ processes: [ProcessUse], matching text: String = "", user: UInt32? = nil, by sort: ProcessSort
    ) -> [ProcessUse] {
        let words = text.lowercased().split(separator: " ")
        let found = processes.filter { use in
            if let user, use.process.user != user { return false }
            return words.allSatisfy { word in
                use.process.name.lowercased().contains(word)
                    || use.process.command.contains { $0.lowercased().contains(word) }
                    || "\(use.process.id.number)" == word
            }
        }
        return found.sorted { lhs, rhs in
            switch sort {
            case .processor where lhs.processor != rhs.processor: return lhs.processor > rhs.processor
            case .memory where lhs.process.memory != rhs.process.memory: return lhs.process.memory > rhs.process.memory
            default:
                let names = (lhs.process.name.lowercased(), rhs.process.name.lowercased())
                return names.0 != names.1 ? names.0 < names.1 : lhs.id.number < rhs.id.number
            }
        }
    }
}
