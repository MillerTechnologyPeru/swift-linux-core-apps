//
//  AlarmQueue.swift
//  CoreApps
//

/// The alarms that came due and wait their turn to ring, and those snoozed.
///
/// Alarms come due whether or not one is ringing: each rings in turn, and
/// each has a snooze of its own.
public struct AlarmQueue: Equatable, Sendable {

    private struct Snoozed: Equatable, Sendable {
        var alarm: Alarm
        /// When it rings again, on a steady clock.
        var time: Double
    }

    /// The alarms to ring, the next first.
    public private(set) var waiting: [Alarm] = []

    private var snoozed: [Snoozed] = []

    public init() { }

    /// Looks for alarms that came due between two moments, and snoozes that
    /// are over, and puts them in line.
    ///
    /// - Parameters:
    ///   - time: Now, on a steady clock.
    ///   - elapsed: The seconds between the moments, on that clock.
    /// - Returns: The alarms that came due by themselves.
    @discardableResult
    public mutating func check(
        _ alarms: [Alarm], after earlier: LocalTime, until now: LocalTime, at time: Double, elapsed: Double
    ) -> [Alarm] {
        for over in snoozed where over.time <= time {
            add(over.alarm)
        }
        snoozed.removeAll { $0.time <= time }
        let due = alarms.filter { $0.goesOff(after: earlier, until: now, elapsed: elapsed) }
        for alarm in due { add(alarm) }
        return due
    }

    private mutating func add(_ alarm: Alarm) {
        guard !waiting.contains(where: { $0.id == alarm.id }) else { return }
        waiting.append(alarm)
    }

    /// Takes the alarm to ring now out of the line.
    public mutating func next() -> Alarm? {
        waiting.isEmpty ? nil : waiting.removeFirst()
    }

    /// Puts an alarm off until a time on the steady clock.
    public mutating func snooze(_ alarm: Alarm, until time: Double) {
        snoozed.removeAll { $0.alarm.id == alarm.id }
        snoozed.append(Snoozed(alarm: alarm, time: time))
    }

    /// Forgets an alarm that was deleted, changed or switched off.
    public mutating func cancel(_ id: Alarm.ID) {
        waiting.removeAll { $0.id == id }
        snoozed.removeAll { $0.alarm.id == id }
    }
}
