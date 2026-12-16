//
//  UseChart.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import SystemMonitorCore

/// The two colors of the charts' lines: told apart by people who see few
/// colors, on a light background and a dark one.
enum ChartColor: Hashable {

    case first
    case second

    func color(in scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.first, .dark): Color(red: 0.2, green: 0.55, blue: 0.93)
        case (.first, _): Color(red: 0.145, green: 0.49, blue: 0.88)
        case (.second, .dark): Color(red: 0.905, green: 0.4, blue: 0.14)
        case (.second, _): Color(red: 0.957, green: 0.447, blue: 0.19)
        }
    }
}

/// The last two minutes as lines, the newest at the right: one with a wash
/// of its color below it, or two against each other.
struct UseChart: View {

    let lines: [(history: History, color: ChartColor)]

    /// The value at the top.
    let top: Double

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // The values drawn are read here, so that a new one draws again.
        let lines = lines, top = top, scheme = colorScheme
        return Canvas { context, size in
            for step in 0...2 {
                var rule = Path()
                let y = size.height * CGFloat(step) / 2
                rule.move(to: CGPoint(x: 0, y: min(max(y, 0.5), size.height - 0.5)))
                rule.addLine(to: CGPoint(x: size.width, y: min(max(y, 0.5), size.height - 0.5)))
                context.stroke(rule, with: .color(Color.secondary.opacity(0.2)), lineWidth: 1)
            }
            for line in lines {
                let points = Self.points(of: line.history, top: top, in: size)
                guard let first = points.first, let last = points.last, points.count > 1 else { continue }
                let color = line.color.color(in: scheme)
                var path = Path()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                if lines.count == 1 {
                    var area = path
                    area.addLine(to: CGPoint(x: last.x, y: size.height))
                    area.addLine(to: CGPoint(x: first.x, y: size.height))
                    area.closeSubpath()
                    context.fill(area, with: .color(color.opacity(0.1)))
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(height: 72)
        .accessibilityHidden(true)
    }

    /// Where the values are, with the line's width kept inside.
    private static func points(of history: History, top: Double, in size: CGSize) -> [CGPoint] {
        history.values.indices.map { index in
            let height = top > 0 ? min(max(history.values[index] / top, 0), 1) : 0
            return CGPoint(
                x: CGFloat(history.place(of: index)) * (size.width - 2) + 1,
                y: size.height - 1 - CGFloat(height) * (size.height - 2)
            )
        }
    }
}

#endif
