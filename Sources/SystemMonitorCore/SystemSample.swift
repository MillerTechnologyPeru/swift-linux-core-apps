//
//  SystemSample.swift
//  CoreApps
//

/// What the kernel has counted up to a moment: two of them say how busy the
/// computer was between.
public struct SystemSample: Equatable, Sendable {

    /// When it was taken, in seconds on a steady clock.
    public var time: Double

    /// Every processor together.
    public var processor: ProcessorTime

    /// Each processor by its number. One may be switched off meanwhile.
    public var cores: [Int: ProcessorTime]

    public var memory: MemoryUse

    /// Bytes read from the disks, and written to them.
    public var disk: Traffic

    /// Bytes received from the network, and sent to it.
    public var network: Traffic

    public init(
        time: Double, processor: ProcessorTime = ProcessorTime(), cores: [Int: ProcessorTime] = [:],
        memory: MemoryUse = MemoryUse(), disk: Traffic = Traffic(), network: Traffic = Traffic()
    ) {
        self.time = time
        self.processor = processor
        self.cores = cores
        self.memory = memory
        self.disk = disk
        self.network = network
    }
}

/// The time a processor has spent, in the kernel's ticks.
public struct ProcessorTime: Equatable, Sendable {

    public var busy: UInt64

    public var total: UInt64

    public init(busy: UInt64 = 0, total: UInt64 = 0) {
        self.busy = busy
        self.total = total
    }

    /// How much of the time since an earlier count it was busy, from 0 to 1.
    /// The kernel may count a little back, and starts over for a processor
    /// that was switched off.
    public func use(since old: ProcessorTime) -> Double {
        guard total > old.total, busy > old.busy else { return 0 }
        return min(1, Double(busy - old.busy) / Double(total - old.total))
    }
}

/// How the memory is used, in bytes.
public struct MemoryUse: Equatable, Sendable {

    public var total: Int64

    /// What programs can still have, with what the kernel gives back when
    /// it's asked to.
    public var available: Int64

    public var swapTotal: Int64

    public var swapFree: Int64

    public init(total: Int64 = 0, available: Int64 = 0, swapTotal: Int64 = 0, swapFree: Int64 = 0) {
        self.total = total
        self.available = available
        self.swapTotal = swapTotal
        self.swapFree = swapFree
    }

    public var used: Int64 { max(0, total - available) }

    public var swapUsed: Int64 { max(0, swapTotal - swapFree) }

    /// How much of it is used, from 0 to 1.
    public var fraction: Double {
        total > 0 ? min(1, Double(used) / Double(total)) : 0
    }
}

/// Bytes that came in and went out, for each device that counts them: one
/// that's unplugged takes its count with it.
public struct Traffic: Equatable, Sendable {

    public struct Count: Equatable, Sendable {

        public var incoming: UInt64

        public var outgoing: UInt64

        public init(incoming: UInt64, outgoing: UInt64) {
            self.incoming = incoming
            self.outgoing = outgoing
        }
    }

    public var devices: [String: Count]

    public init(devices: [String: Count] = [:]) {
        self.devices = devices
    }

    /// Bytes a second since an earlier count. A device that wasn't there
    /// then, or that started over, counts from the next time.
    public func rate(since old: Traffic, seconds: Double) -> TrafficRate {
        guard seconds > 0 else { return TrafficRate() }
        var incoming = 0.0, outgoing = 0.0
        for (name, count) in devices {
            guard let before = old.devices[name] else { continue }
            if count.incoming > before.incoming { incoming += Double(count.incoming - before.incoming) }
            if count.outgoing > before.outgoing { outgoing += Double(count.outgoing - before.outgoing) }
        }
        return TrafficRate(incoming: incoming / seconds, outgoing: outgoing / seconds)
    }
}

/// Bytes a second.
public struct TrafficRate: Equatable, Sendable {

    public var incoming: Double

    public var outgoing: Double

    public init(incoming: Double = 0, outgoing: Double = 0) {
        self.incoming = incoming
        self.outgoing = outgoing
    }
}

/// How busy the computer was between two samples.
public struct SystemUse: Equatable, Sendable {

    /// From 0 to 1, over every processor.
    public var processor: Double

    /// The same for each, in their order.
    public var cores: [Double]

    public var memory: MemoryUse

    public var disk: TrafficRate

    public var network: TrafficRate

    public init(from old: SystemSample, to new: SystemSample) {
        let seconds = new.time - old.time
        processor = new.processor.use(since: old.processor)
        cores = new.cores.sorted { $0.key < $1.key }.map { number, time in
            old.cores[number].map { time.use(since: $0) } ?? 0
        }
        memory = new.memory
        disk = new.disk.rate(since: old.disk, seconds: seconds)
        network = new.network.rate(since: old.network, seconds: seconds)
    }
}
