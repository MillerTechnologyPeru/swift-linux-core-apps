import Foundation
import Testing
@testable import SystemMonitorCore

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// A folder with files in it as `/proc` and `/sys` have them.
private final class Root: @unchecked Sendable {

    let url = FileManager.default.temporaryDirectory.appendingPathComponent("SystemMonitor-\(UUID().uuidString)", isDirectory: true)

    var files: ProcFiles { ProcFiles(root: url) }

    func write(_ text: String, to path: String) throws {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func writeProcess(_ number: Int32, name: String = "sleep", start: UInt64 = 100, user: UInt32 = 1000, ticks: UInt64 = 0) throws {
        try write(
            "\(number) (\(name)) S 1 1 1 0 -1 4194560 1 0 0 0 \(ticks) 0 0 0 20 0 1 0 \(start) 1000 1 18446744073709551615",
            to: "proc/\(number)/stat"
        )
        try write("Name:\t\(name)\nUid:\t\(user)\t\(user)\t\(user)\t\(user)\nVmRSS:\t    1252 kB\n", to: "proc/\(number)/status")
        try write("\(name)\0" + "60\0", to: "proc/\(number)/cmdline")
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

@Suite struct SystemSampleTests {

    @Test func processorTimesLeaveOutWaitingAndCountGuestsOnce() {
        let (whole, cores) = ProcFiles.processors("""
        cpu  100 10 40 800 50 0 0 0 30 0
        cpu0 60 10 20 400 10 0 0 0 30 0
        cpu2 40 0 20 400 40 0 0 0 0 0
        intr 1234
        """)
        #expect(whole == ProcessorTime(busy: 150, total: 1000))
        #expect(cores == [0: ProcessorTime(busy: 90, total: 500), 2: ProcessorTime(busy: 60, total: 500)])
    }

    @Test func useIsWhatChangedBetweenTwoSamples() {
        let old = ProcessorTime(busy: 100, total: 1000)
        #expect(ProcessorTime(busy: 150, total: 1100).use(since: old) == 0.5)
        // One that started over, or that the kernel counted back.
        #expect(ProcessorTime(busy: 5, total: 10).use(since: old) == 0)
        #expect(ProcessorTime(busy: 99, total: 1100).use(since: old) == 0)
        #expect(old.use(since: old) == 0)
    }

    @Test func aProcessorSwitchedOnMeanwhileIsIdle() {
        let old = SystemSample(time: 0, cores: [0: ProcessorTime(busy: 0, total: 0)])
        let new = SystemSample(time: 1, cores: [1: ProcessorTime(busy: 90, total: 100), 0: ProcessorTime(busy: 50, total: 100)])
        #expect(SystemUse(from: old, to: new).cores == [0.5, 0])
    }

    @Test func memoryUsedIsWhatIsNotAvailable() {
        let memory = ProcFiles.memory("MemTotal: 1000 kB\nMemFree: 100 kB\nMemAvailable: 600 kB\nSwapTotal: 200 kB\nSwapFree: 150 kB\n")
        #expect(memory.used == 400 * 1024)
        #expect(memory.fraction == 0.4)
        #expect(memory.swapUsed == 50 * 1024)
        let old = ProcFiles.memory("MemTotal: 1000 kB\nMemFree: 100 kB\nBuffers: 50 kB\nCached: 250 kB\n")
        #expect(old.available == 400 * 1024)
        #expect(MemoryUse().fraction == 0)
    }

    @Test func disksCountWithoutTheirPartitions() throws {
        let root = Root()
        try root.write("cpu 1 1 1 1\n", to: "proc/stat")
        try root.write("""
         259 0 nvme0n1 10 0 100 5 20 0 200 5 0 0 0
         259 1 nvme0n1p1 10 0 100 5 20 0 200 5 0 0 0
         253 0 dm-0 10 0 100 5 20 0 200 5 0 0 0
         7 0 loop0 10 0 100 5 20 0 200 5 0 0 0
         8 0 sda 1 0 8 5 2 0 4 5 0 0 0
        """, to: "proc/diskstats")
        for name in ["nvme0n1", "dm-0", "loop0", "sda"] { try root.write("", to: "sys/block/\(name)/stat") }
        let disk = try #require(root.files.sample(at: 0)).disk
        #expect(disk.devices == [
            "nvme0n1": .init(incoming: 51_200, outgoing: 102_400), "sda": .init(incoming: 4096, outgoing: 2048),
        ])
    }

    private static let interfaces = """
    Inter-|   Receive                                                |  Transmit
     face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
        lo:     500       0    0    0    0     0          0         0      500       0    0    0    0     0       0          0
      wlan0:1000       1    0    0    0     0          0         0      300       0    0    0    0     0       0          0
       wg0:     900       0    0    0    0     0          0         0      200       0    0    0    0     0       0          0
    """

    @Test func theNetworkCountsItsHardware() {
        let hardware = ProcFiles.network(Self.interfaces) { $0 == "wlan0" }
        #expect(hardware.devices == ["wlan0": .init(incoming: 1000, outgoing: 300)])
        // In a container there's none.
        #expect(ProcFiles.network(Self.interfaces) { _ in false }.devices.keys.sorted() == ["wg0", "wlan0"])
    }

    @Test func ratesCopeWithDevicesThatComeAndGo() {
        let old = Traffic(devices: ["a": .init(incoming: 1000, outgoing: 0), "b": .init(incoming: 9000, outgoing: 9000)])
        let new = Traffic(devices: [
            "a": .init(incoming: 3000, outgoing: 500), "b": .init(incoming: 10, outgoing: 10), "c": .init(incoming: 1 << 40, outgoing: 0),
        ])
        #expect(new.rate(since: old, seconds: 2) == TrafficRate(incoming: 1000, outgoing: 250))
        #expect(new.rate(since: old, seconds: 0) == TrafficRate())
    }

    @Test func aSystemWithoutTheFilesIsNotSupported() {
        let root = Root()
        #expect(!root.files.isSupported)
        #expect(root.files.sample(at: 0) == nil)
        #expect(root.files.processes().isEmpty)
    }
}

@Suite struct HistoryTests {

    @Test func theLastValuesAreKept() {
        var history = History(limit: 3)
        for value in [1.0, 2, 3, 4, .nan] { history.append(value) }
        #expect(history.values == [3, 4, 0])
    }

    @Test func theNewestIsAtTheEnd() {
        var history = History(limit: 5)
        history.append(1)
        #expect(history.place(of: 0) == 1)
        history.append(2)
        #expect(history.place(of: 0) == 0.75)
        #expect(history.place(of: 1) == 1)
    }

    @Test func aChartsTopIsRound() {
        func top(_ value: Double) -> Double {
            var history = History()
            history.append(value)
            return ChartScale.top(for: [history])
        }
        #expect(top(0) == 100_000)
        #expect(top(100_001) == 200_000)
        #expect(top(1_000_000) == 1_000_000)
        #expect(top(3_400_000) == 5_000_000)
        #expect(top(51_000_000) == 100_000_000)
        #expect(ChartScale.top(for: []) == 100_000)
    }
}

@Suite struct ProcessTests {

    @Test func aNameMayHaveParenthesesAndSpaces() throws {
        let process = try #require(ProcFiles.process(stat: "42 (a) b (c)) R 7 1 1 0 -1 0 1 0 0 0 30 12 0 0 20 0 5 0 777 1000 1 0"))
        #expect(process.id == .init(number: 42, start: 777))
        #expect(process.name == "a) b (c)")
        #expect(process.state == .running)
        #expect(process.parent == 7)
        #expect(process.ticks == 42)
        #expect(process.threads == 5)
        #expect(ProcFiles.process(stat: "42 (cut short) R 7") == nil)
        #expect(ProcFiles.process(stat: "") == nil)
    }

    @Test func processesAreReadWithTheirUserAndMemory() throws {
        let root = Root()
        try root.writeProcess(42)
        try root.write("", to: "proc/meminfo")
        try root.write("", to: "proc/99/stat")
        let process = try #require(root.files.processes().first)
        #expect(root.files.processes().count == 1)
        #expect(process.user == 1000)
        #expect(process.memory == 1252 * 1024)
        #expect(process.command == ["sleep", "60"])
    }

    @Test func aNameCutShortIsMadeWhole() {
        #expect(ProcFiles.name("xdg-desktop-por", command: ["/usr/libexec/xdg-desktop-portal"]) == "xdg-desktop-portal")
        #expect(ProcFiles.name("python3", command: ["/usr/bin/python3.12"]) == "python3")
        #expect(ProcFiles.name("a-renamed-threa", command: ["/usr/bin/other"]) == "a-renamed-threa")
    }

    private func sample(_ number: Int32, _ name: String = "p", start: UInt64 = 1, ticks: UInt64 = 0, user: UInt32 = 1, memory: Int64 = 0) -> ProcessSample {
        ProcessSample(id: .init(number: number, start: start), name: name, command: ["/bin/" + name], user: user, ticks: ticks, memory: memory)
    }

    @Test func useIsOfOneProcessor() {
        let old = [sample(1, ticks: 100), sample(2, ticks: 500)]
        // 2 ended, and another has its number.
        let new = [sample(1, ticks: 500), sample(2, start: 9, ticks: 20)]
        #expect(ProcessList.use(from: old, to: new, seconds: 2).map(\.processor) == [2, 0.1])
        // Nothing is said of any at first.
        #expect(ProcessList.use(from: [], to: new, seconds: 2).map(\.processor) == [0, 0])
    }

    @Test func processesAreFoundAndSorted() {
        let uses = [
            ProcessUse(process: sample(1, "beta", user: 5, memory: 30), processor: 0.1),
            ProcessUse(process: sample(2, "Alpha", user: 5, memory: 10), processor: 0.1),
            ProcessUse(process: sample(3, "gamma", user: 0, memory: 20), processor: 0.9),
        ]
        func numbers(_ text: String = "", user: UInt32? = nil, by sort: ProcessSort) -> [Int32] {
            ProcessList.shown(uses, matching: text, user: user, by: sort).map(\.id.number)
        }
        #expect(numbers(by: .processor) == [3, 2, 1])
        #expect(numbers(by: .memory) == [1, 3, 2])
        #expect(numbers(by: .name) == [2, 1, 3])
        #expect(numbers(user: 5, by: .name) == [2, 1])
        #expect(numbers("ALPHA", by: .name) == [2])
        #expect(numbers("bin mm", by: .name) == [3])
        #expect(numbers("3", by: .name) == [3])
    }

    @Test func figuresAreShort() {
        #expect(UseText.percent(0) == "0%")
        #expect(UseText.percent(0.0042) == "0.4%")
        #expect(UseText.percent(0.0998) == "10%")
        #expect(UseText.percent(1.5) == "150%")
        #expect(UseText.rate(1_500_000) == "1.5 MB/s")
        #expect(UseText.rate(.nan) == "0 bytes/s")
    }
}

@Suite struct ProcessControlTests {

    /// The signals sent.
    private final class Signals: @unchecked Sendable {
        var sent: [[Int32]] = []
    }

    private func control(_ root: Root, _ signals: Signals, answer: Int32 = 0) -> ProcessControl {
        ProcessControl(files: root.files, user: 1000, monitor: 7) { number, signal in
            signals.sent.append([number, signal])
            return answer
        }
    }

    @Test func aProcessOfTheUsersIsEnded() throws {
        let root = Root(), signals = Signals()
        try root.writeProcess(42)
        let process = try #require(root.files.process(42))
        try control(root, signals).end(process)
        try control(root, signals).end(process, force: true)
        #expect(signals.sent == [[42, SIGTERM], [42, SIGKILL]])
    }

    @Test func anotherWithItsNumberIsLeftAlone() throws {
        let root = Root(), signals = Signals()
        try root.writeProcess(42)
        let process = try #require(root.files.process(42))
        try root.writeProcess(42, start: 200)
        #expect(throws: ProcessControl.Failure.gone) { try control(root, signals).end(process) }
        try FileManager.default.removeItem(at: root.url.appendingPathComponent("proc/42"))
        #expect(throws: ProcessControl.Failure.gone) { try control(root, signals).end(process) }
        #expect(signals.sent.isEmpty)
    }

    @Test func othersAndTheMonitorAreNot() throws {
        let root = Root(), signals = Signals()
        try root.writeProcess(42, user: 0)
        try root.writeProcess(7)
        try root.writeProcess(1)
        for (number, failure) in [(42, ProcessControl.Failure.notYours), (7, .isMonitor), (1, .notYours)] as [(Int32, ProcessControl.Failure)] {
            let process = try #require(root.files.process(number))
            #expect(!control(root, signals).canEnd(process))
            #expect(throws: failure) { try control(root, signals).end(process) }
        }
        #expect(signals.sent.isEmpty)
    }

    @Test func aRefusalIsSaid() throws {
        let root = Root(), signals = Signals()
        try root.writeProcess(42)
        let process = try #require(root.files.process(42))
        #expect(throws: ProcessControl.Failure.refused(EPERM)) { try control(root, signals, answer: EPERM).end(process) }
        #expect(throws: ProcessControl.Failure.gone) { try control(root, signals, answer: ESRCH).end(process) }
    }

    #if os(Linux)
    @Test func aRealProcessIsFoundAndEnded() throws {
        let sleep = Process()
        sleep.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleep.arguments = ["60"]
        // A process has the signals blocked that the thread starting it has,
        // and a test's thread has them all.
        var none = sigset_t(), blocked = sigset_t()
        sigemptyset(&none)
        pthread_sigmask(SIG_SETMASK, &none, &blocked)
        defer { pthread_sigmask(SIG_SETMASK, &blocked, nil) }
        try sleep.run()
        defer { if sleep.isRunning { sleep.terminate() } }
        let process = try #require(ProcFiles().processes().first { $0.id.number == sleep.processIdentifier })
        #expect(process.user == getuid())
        try ProcessControl().end(process)
        sleep.waitUntilExit()
        #expect(sleep.terminationReason == .uncaughtSignal)
        #expect(ProcFiles().sample(at: 0)?.memory.total ?? 0 > 0)
    }
    #endif
}
