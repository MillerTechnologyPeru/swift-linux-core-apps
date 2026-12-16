//
//  History.swift
//  CoreApps
//

/// The last values of something, the oldest first, for a chart of them.
public struct History: Equatable, Sendable {

    public private(set) var values: [Double] = []

    /// How many are kept.
    public let limit: Int

    public init(limit: Int = 60) {
        self.limit = limit
    }

    public mutating func append(_ value: Double) {
        values.append(value.isFinite ? value : 0)
        if values.count > limit { values.removeFirst(values.count - limit) }
    }

    public var last: Double? { values.last }

    /// Where a value is across the chart, from 0 to 1. The last is at its
    /// end, and those before there were as many as it holds are left out.
    public func place(of index: Int) -> Double {
        limit > 1 ? 1 - Double(values.count - 1 - index) / Double(limit - 1) : 1
    }
}

/// The top of a chart of bytes a second: a round number the values fit
/// under, so that it changes seldom.
public enum ChartScale {

    /// Below this, what's going on is hardly anything, and looks it.
    public static let least = 100_000.0

    public static func top(for histories: [History]) -> Double {
        let most = histories.flatMap(\.values).max() ?? 0
        guard most > least else { return least }
        var unit = least
        while unit * 10 < most { unit *= 10 }
        return [1, 2, 5, 10].map { $0 * unit }.first { $0 >= most } ?? unit * 10
    }
}
