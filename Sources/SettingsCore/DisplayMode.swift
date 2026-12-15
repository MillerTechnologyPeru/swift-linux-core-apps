//
//  DisplayMode.swift
//  CoreApps
//

import Foundation

/// A size and refresh rate a screen can show.
public struct DisplayMode: Hashable, Sendable {

    /// Its size in pixels, as the screen is before it's turned.
    public var width: Int

    public var height: Int

    /// Pictures in a thousand seconds, or 0 when the screen doesn't say.
    public var refresh: Int

    /// Whether it's the one the screen says suits it.
    public var isPreferred: Bool

    public init(width: Int, height: Int, refresh: Int = 0, isPreferred: Bool = false) {
        self.width = width
        self.height = height
        self.refresh = refresh
        self.isPreferred = isPreferred
    }

    public var resolution: Resolution {
        Resolution(width: width, height: height)
    }

    /// The rate, such as `59.95 Hz`, or `60 Hz` for a whole number.
    public var refreshTitle: String {
        guard refresh > 0 else { return "Automatic" }
        let hertz = (Double(refresh) / 10).rounded() / 100
        return hertz == hertz.rounded() ? "\(Int(hertz)) Hz" : "\(String(format: "%.2f", hertz)) Hz"
    }

    /// A size in pixels.
    public struct Resolution: Hashable, Sendable {

        public var width: Int

        public var height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }

        public var title: String {
            "\(width) × \(height)"
        }
    }
}

/// What a screen is used for among the others.
public enum DisplayUse: Hashable, Sendable {

    /// It has the menu bar and the dock.
    case main

    /// It has windows of its own.
    case extended

    /// It shows the same as another, by its connector's name.
    case mirror(String)

    case off
}

/// Whether a screen can wait for an app's next picture, and does.
public enum VariableRefresh: UInt32, Hashable, Sendable {
    case unavailable = 0
    case off = 1
    case on = 2
}

// MARK: - What a screen can show

public extension Display {

    /// The sizes it can have, largest first, or none when it doesn't say.
    var resolutions: [DisplayMode.Resolution] {
        Set(modes.map(\.resolution)).sorted { ($0.width * $0.height, $0.width) > ($1.width * $1.height, $1.width) }
    }

    var resolution: DisplayMode.Resolution {
        DisplayMode.Resolution(width: pixelWidth, height: pixelHeight)
    }

    /// A size in a menu, saying which one suits the screen.
    func title(of resolution: DisplayMode.Resolution) -> String {
        let isPreferred = modes.contains { $0.isPreferred && $0.resolution == resolution }
        return resolution.title + (isPreferred && resolutions.count > 1 ? " (Recommended)" : "")
    }

    /// The modes of its size, fastest first, each rate once.
    var refreshRates: [DisplayMode] {
        var rates: [DisplayMode] = []
        for mode in modes.filter({ $0.resolution == resolution }).sorted(by: { $0.refresh > $1.refresh })
            where !rates.contains(where: { $0.refreshTitle == mode.refreshTitle }) {
            rates.append(mode)
        }
        return rates
    }

    /// The one it has, of those, or `nil` when it's none of them.
    var refreshRate: DisplayMode? {
        refreshRates.min { abs($0.refresh - refresh) < abs($1.refresh - refresh) }
    }

    /// What it shows at another size: the mode that suits it if that's the
    /// size, and otherwise the fastest.
    func mode(for resolution: DisplayMode.Resolution) -> DisplayMode? {
        let modes = modes.filter { $0.resolution == resolution }
        return modes.first(where: \.isPreferred) ?? modes.max { $0.refresh < $1.refresh }
    }

    var use: DisplayUse {
        if !isOn {
            return .off
        }
        return mirrored.map(DisplayUse.mirror) ?? (isMain ? .main : .extended)
    }

    /// Whether it's one of the screens windows are on.
    var isShown: Bool {
        isOn && mirrored == nil
    }
}

// MARK: - Arranging them

/// Where screens can be beside one another.
public enum DisplayArrangement {

    /// How near its edge has to be to another's to be level with it, as a
    /// part of the screen's size.
    private static let reach = 0.08

    /// The corners of the screens once one has been let go of somewhere, by
    /// name: at the nearest place beside another one, over none of them,
    /// with all of them still together. `nil` when that's where it was, or
    /// it's the only one.
    public static func moving(_ name: String, to point: (x: Double, y: Double), in displays: [Display]) -> [String: (x: Int, y: Int)]? {
        let shown = displays.filter(\.isShown)
        guard let moved = shown.first(where: { $0.name == name }) else { return nil }
        let others = shown.filter { $0.name != name }
        var best: (distance: Double, x: Int, y: Int)?
        for other in others {
            for (x, y) in places(of: moved, beside: other, near: point) {
                var placed = moved
                placed.x = x
                placed.y = y
                guard !others.contains(where: placed.overlaps), areTogether(others + [placed]) else { continue }
                let distance = (Double(x) - point.x) * (Double(x) - point.x) + (Double(y) - point.y) * (Double(y) - point.y)
                if best == nil || distance < best!.distance {
                    best = (distance, x, y)
                }
            }
        }
        guard let best, (best.x, best.y) != (moved.x, moved.y) else { return nil }
        var points = Dictionary(uniqueKeysWithValues: others.map { ($0.name, (x: $0.x, y: $0.y)) })
        points[name] = (best.x, best.y)
        return points
    }

    /// The places on each side of another screen that are nearest a point:
    /// level with one of its edges or its middle when they're near that.
    private static func places(of moved: Display, beside other: Display, near point: (x: Double, y: Double)) -> [(x: Int, y: Int)] {
        let x = along(point.x, length: moved.width, other: other.x, otherLength: other.width)
        let y = along(point.y, length: moved.height, other: other.y, otherLength: other.height)
        return [
            (other.x - moved.width, y), (other.x + other.width, y),
            (x, other.y - moved.height), (x, other.y + other.height),
        ]
    }

    private static func along(_ value: Double, length: Int, other: Int, otherLength: Int) -> Int {
        let start = other, end = other + otherLength - length, middle = other + (otherLength - length) / 2
        let near = Double(length) * reach
        for level in [start, end, middle] where abs(value - Double(level)) <= near {
            return level
        }
        // Far enough along it for the pointer to cross.
        let least = min(length, otherLength) / 8
        return Int(min(max(value, Double(other - length + least)), Double(other + otherLength - least)).rounded())
    }

    /// Whether the pointer can get from each to every other.
    static func areTogether(_ displays: [Display]) -> Bool {
        var apart = displays
        guard let first = apart.popLast() else { return true }
        var reached = [first]
        while let display = reached.popLast() {
            reached += apart.filter(display.touches)
            apart.removeAll(where: display.touches)
        }
        return apart.isEmpty
    }
}

extension Display {

    func overlaps(_ other: Display) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }

    /// Whether they share some of an edge, more than a corner.
    func touches(_ other: Display) -> Bool {
        let across = min(x + width, other.x + other.width) - max(x, other.x)
        let down = min(y + height, other.y + other.height) - max(y, other.y)
        return (across == 0 && down > 0) || (down == 0 && across > 0)
    }
}
