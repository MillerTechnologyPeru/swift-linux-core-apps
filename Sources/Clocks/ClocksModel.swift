//
//  ClocksModel.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import ClocksCore
import CoreAppsUI
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Darwin)
import Darwin
#endif

/// What's ringing.
enum Ringing: Equatable {
    case alarm(Alarm)
    case timer

    var title: String {
        switch self {
        case let .alarm(alarm): alarm.title
        case .timer: "Timer"
        }
    }
}

/// What the clocks keep between launches.
private struct Saved: Codable {
    var cities: [String]
    var alarms: [Alarm]
    var uses24Hour: Bool?
    var stopwatch: Stopwatch?
    var timer: CountdownTimer?
    /// When this was kept, on the steady clock the two above go by and on
    /// the wall's, which goes on when the computer is off.
    var steadyTime: Double?
    var date: Date?
}

/// The places shown, the alarms, the stopwatch and the timer, and whatever
/// is ringing.
@MainActor
final class ClocksModel: ObservableObject {

    /// The time zones of the places shown, by their identifiers.
    @Published var cities: [String] { didSet { save() } }

    @Published var alarms: [Alarm] { didSet { save() } }

    @Published var uses24Hour: Bool { didSet { save() } }

    @Published var stopwatch = Stopwatch() { didSet { save() } }

    @Published var timer = CountdownTimer(duration: 5 * 60) { didSet { save() } }

    @Published private(set) var ringing: Ringing?

    /// The alarms due while something else rings, and those snoozed.
    private var queue = AlarmQueue()

    /// The time last looked at, for telling which alarms passed: the local
    /// time, and the steady clock's.
    private var lastCheck: (local: LocalTime, steady: Double)

    private let chime = ChimePlayer()

    private let file: URL

    /// Whether changes are kept: not over a file that couldn't be read.
    private var keepsChanges = true

    /// Seconds on a steady clock, which the stopwatch and timer go by. It
    /// goes on while the computer sleeps, as theirs must.
    static var now: Double {
        var time = timespec()
        #if canImport(Darwin)
        clock_gettime(CLOCK_MONOTONIC, &time)
        #else
        clock_gettime(CLOCK_BOOTTIME, &time)
        #endif
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    init() {
        file = Self.storeURL()
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        cities = saved?.cities ?? Self.defaultCities
        alarms = saved?.alarms ?? []
        uses24Hour = saved?.uses24Hour ?? Self.localeUses24Hour
        lastCheck = (Self.localTime(), Self.now)
        if saved == nil, FileManager.default.fileExists(atPath: file.path) {
            keepsChanges = setAsideUnreadable(file) != nil
        }
        if let saved, let steadyTime = saved.steadyTime, let date = saved.date {
            // How far today's steady clock is ahead of where the last would
            // have been by now.
            let ahead = Self.now - (steadyTime + max(0, Date().timeIntervalSince(date)))
            if var stopwatch = saved.stopwatch {
                stopwatch.move(by: ahead)
                self.stopwatch = stopwatch
            }
            if var timer = saved.timer {
                timer.move(by: ahead)
                self.timer = timer
            }
        }
    }

    // MARK: Keeping

    private static let defaultCities = ["America/Los_Angeles", "America/New_York", "Europe/London", "Asia/Tokyo"]

    /// Where the clocks keep what they keep: the configuration folder on
    /// Linux, Application Support on Apple's systems.
    private static func storeURL() -> URL {
        #if canImport(Darwin)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        #else
        var base = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(".config", isDirectory: true)
        if let path = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], path.hasPrefix("/") {
            base = URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        return base.appendingPathComponent("clocks", isDirectory: true).appendingPathComponent("clocks.json")
    }

    private func save() {
        guard keepsChanges else { return }
        let saved = Saved(
            cities: cities, alarms: alarms, uses24Hour: uses24Hour,
            stopwatch: stopwatch, timer: timer, steadyTime: Self.now, date: Date()
        )
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Whether the user's locale writes times on a 24-hour clock.
    private static var localeUses24Hour: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? ""
        return !format.contains("a")
    }

    // MARK: Time

    /// A moment as alarms see it: here, by the day of the week.
    static func localTime(_ date: Date = Date()) -> LocalTime {
        let parts = Calendar.current.dateComponents([.weekday, .hour, .minute, .second, .nanosecond], from: date)
        let second = Double(parts.second ?? 0) + Double(parts.nanosecond ?? 0) / 1e9
        return LocalTime(weekday: (parts.weekday ?? 1) - 1, hour: parts.hour ?? 0, minute: parts.minute ?? 0, second: second)
    }

    /// The alarm that goes off next, and how long until it does.
    var nextAlarm: (alarm: Alarm, seconds: Double)? {
        let now = Self.localTime()
        return alarms
            .compactMap { alarm in alarm.secondsUntilNext(from: now).map { (alarm, $0) } }
            .min { $0.1 < $1.1 }
    }

    // MARK: Alarms

    func add(_ alarm: Alarm) {
        alarms.append(alarm)
        sortAlarms()
    }

    func update(_ alarm: Alarm) {
        guard let index = alarms.firstIndex(where: { $0.id == alarm.id }) else { return add(alarm) }
        queue.cancel(alarm.id)
        alarms[index] = alarm
        sortAlarms()
    }

    func delete(_ alarm: Alarm) {
        queue.cancel(alarm.id)
        alarms.removeAll { $0.id == alarm.id }
    }

    func setEnabled(_ isEnabled: Bool, for alarm: Alarm) {
        guard let index = alarms.firstIndex(where: { $0.id == alarm.id }) else { return }
        if !isEnabled { queue.cancel(alarm.id) }
        alarms[index].isEnabled = isEnabled
    }

    private func sortAlarms() {
        alarms.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
    }

    // MARK: Ringing

    /// Looks at the time: called a few times a second while open. What
    /// comes due while something rings waits its turn.
    func tick() {
        let now = Self.localTime()
        let steady = Self.now
        let due = queue.check(alarms, after: lastCheck.local, until: now, at: steady, elapsed: steady - lastCheck.steady)
        for alarm in due where alarm.days.isEmpty {
            // An alarm for once turns itself off.
            if let index = alarms.firstIndex(where: { $0.id == alarm.id }) { alarms[index].isEnabled = false }
        }
        if ringing == nil {
            if timer.isRunning, timer.isFinished(at: steady) {
                timer.pause(at: steady)
                ring(.timer)
            } else if let alarm = queue.next() {
                ring(.alarm(alarm))
            }
        }
        lastCheck = (now, steady)
        chime.refill()
    }

    func poll() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 250_000_000)
            tick()
        }
    }

    private func ring(_ what: Ringing) {
        ringing = what
        chime.start()
    }

    /// Stops what's ringing. A timer goes back to its length.
    func stopRinging() {
        if ringing == .timer { timer.cancel() }
        ringing = nil
        chime.stop()
    }

    /// Puts the ringing alarm off for a few minutes.
    func snooze() {
        guard case let .alarm(alarm) = ringing else { return stopRinging() }
        queue.snooze(alarm, until: Self.now + Double(Alarm.snoozeMinutes * 60))
        ringing = nil
        chime.stop()
    }
}

#endif
