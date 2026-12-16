//
//  ResumePoints.swift
//  CoreApps
//

/// Where videos were left, to go on from there: the ones watched last.
public struct ResumePoints: Equatable, Sendable {

    private struct Point: Equatable, Sendable {
        var path: String
        /// Seconds into it.
        var position: Int
    }

    /// The one watched last first.
    private var points: [Point] = []

    /// How many videos are remembered.
    static let limit = 100

    public init() { }

    /// Reads what `text` gives. A line that isn't a point is left out.
    public init(_ text: String) {
        for line in text.split(separator: "\n") {
            guard let space = line.firstIndex(of: " "), let position = Int(String(line[..<space])), position > 0 else { continue }
            let path = String(line[line.index(after: space)...])
            guard !path.isEmpty, self.position(for: path) == nil, points.count < Self.limit else { continue }
            points.append(Point(path: path, position: position))
        }
    }

    /// A line for each: the seconds, a space and the path.
    public var text: String {
        var text = ""
        for point in points { text += "\(point.position) \(point.path)\n" }
        return text
    }

    /// Where a video goes on from, in seconds, if it was left part way.
    public func position(for path: String) -> Double? {
        for point in points where point.path == path { return Double(point.position) }
        return nil
    }

    /// Notes where a video is. One hardly begun, as good as over, or short
    /// starts from its start the next time.
    public mutating func note(_ position: Double, of duration: Double?, for path: String) {
        // A line to each: a name with a new line in it can't have one.
        guard let duration, duration.isFinite, position.isFinite, !path.utf8.contains(10) else { return }
        points.removeAll { $0.path == path }
        let credits = duration * 0.05 < 120 ? duration * 0.05 : 120
        guard duration >= 120, position >= 30, position < duration - credits else { return }
        points.insert(Point(path: path, position: Int(position)), at: 0)
        if points.count > Self.limit { points.removeLast() }
    }
}
