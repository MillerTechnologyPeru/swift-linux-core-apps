//
//  RecentCache.swift
//  CoreApps
//

/// What was used last, up to an amount: pictures differ too much in size
/// for a number of them to say how much memory they take.
public struct RecentCache<Key: Hashable, Value> {

    private var values: [Key: (value: Value, cost: Int)] = [:]

    /// The keys, the one used longest ago first.
    private var order: [Key] = []

    /// How much is kept.
    public let limit: Int

    /// How many are kept however much they are: as many as show at once,
    /// or each would push out another that's still showing.
    public let minimumCount: Int

    public private(set) var cost = 0

    public init(limit: Int, minimumCount: Int) {
        self.limit = limit
        self.minimumCount = minimumCount
    }

    public var count: Int { order.count }

    /// The value of a key, which makes it the last used.
    public mutating func value(for key: Key) -> Value? {
        guard let found = values[key] else { return nil }
        if order.last != key {
            order.removeAll { $0 == key }
            order.append(key)
        }
        return found.value
    }

    public mutating func insert(_ value: Value, for key: Key, cost: Int) {
        remove(key)
        values[key] = (value, cost)
        order.append(key)
        self.cost += cost
        while self.cost > limit, order.count > minimumCount {
            remove(order[0])
        }
    }

    public mutating func remove(_ key: Key) {
        guard let removed = values.removeValue(forKey: key) else { return }
        order.removeAll { $0 == key }
        cost -= removed.cost
    }
}
