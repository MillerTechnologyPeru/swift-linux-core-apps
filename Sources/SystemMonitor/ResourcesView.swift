//
//  ResourcesView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import SystemMonitorCore

/// The processor, the memory, the disks and the network: each a figure and
/// a chart of the last two minutes.
struct ResourcesView: View {

    let model: SystemMonitorModel

    var body: some View {
        ScrollView {
            if let use = model.use {
                VStack(spacing: 12) {
                    processor(use)
                    memory(use.memory)
                    traffic(
                        "Disks", use.disk, incoming: ("Read", model.reading), outgoing: ("Written", model.writing), identifier: "disks"
                    )
                    traffic(
                        "Network", use.network, incoming: ("Received", model.receiving), outgoing: ("Sent", model.sending),
                        identifier: "network"
                    )
                    Text("The charts show the last 2 minutes.")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                .padding(Metrics.screenPadding)
            } else {
                ProgressView()
                    .padding(48)
            }
        }
    }

    private func processor(_ use: SystemUse) -> some View {
        Card(title: "Processor", figure: UseText.percent(use.processor), identifier: "processor") {
            UseChart(lines: [(model.processor, .first)], top: 1)
            if use.cores.count > 1 {
                CoresView(cores: use.cores)
            }
        }
    }

    private func memory(_ memory: MemoryUse) -> some View {
        Card(title: "Memory", figure: UseText.percent(memory.fraction), identifier: "memory") {
            UseChart(lines: [(model.memory, .first)], top: 1)
            Text("\(ByteCount.format(memory.used)) of \(ByteCount.format(memory.total)) used")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
            if memory.swapTotal > 0 {
                Text("\(ByteCount.format(memory.swapUsed)) of \(ByteCount.format(memory.swapTotal)) of swap used")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
    }

    private func traffic(
        _ title: String, _ rate: TrafficRate, incoming: (String, History), outgoing: (String, History), identifier: String
    ) -> some View {
        let top = ChartScale.top(for: [incoming.1, outgoing.1])
        return Card(title: title, figure: "", identifier: identifier) {
            UseChart(lines: [(incoming.1, .first), (outgoing.1, .second)], top: top)
            HStack(spacing: 16) {
                LegendEntry(color: .first, title: incoming.0, figure: UseText.rate(rate.incoming))
                LegendEntry(color: .second, title: outgoing.0, figure: UseText.rate(rate.outgoing))
                Spacer(minLength: 0)
            }
            Text("The top line is \(UseText.rate(top)).")
                .font(.caption)
                .foregroundStyle(Color.secondary)
        }
    }
}

/// One of the charts, with its name and its figure now.
private struct Card<Content: View>: View {

    let title: String

    let figure: String

    let identifier: String

    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                Spacer()
                Text(figure)
                    .font(.title2.monospacedDigit())
                    .accessibilityIdentifier(identifier + "-figure")
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.08)))
        .accessibilityIdentifier(identifier)
    }
}

/// What a line of a chart is, and its figure now.
private struct LegendEntry: View {

    let color: ChartColor

    let title: String

    let figure: String

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color.color(in: colorScheme))
                .frame(width: 8, height: 8)
            Text(title)
                .foregroundStyle(Color.secondary)
            Text(figure)
                .monospacedDigit()
        }
        .font(.footnote)
        .lineLimit(1)
    }
}

/// Each processor's use, as a column filled from below.
private struct CoresView: View {

    let cores: [Double]

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cores = cores, color = ChartColor.first.color(in: colorScheme)
        return VStack(alignment: .leading, spacing: 4) {
            Canvas { context, size in
                let gap: CGFloat = 2
                let width = min(24, (size.width - gap * CGFloat(cores.count - 1)) / CGFloat(cores.count))
                for (index, use) in cores.enumerated() {
                    let x = CGFloat(index) * (width + gap)
                    let height = max(1, size.height * CGFloat(min(max(use, 0), 1)))
                    context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)), with: .color(Color.secondary.opacity(0.12)))
                    context.fill(Path(CGRect(x: x, y: size.height - height, width: width, height: height)), with: .color(color))
                }
            }
            .frame(height: 32)
            Text("\(cores.count) cores, the busiest at \(UseText.percent(cores.max() ?? 0))")
                .font(.footnote)
                .foregroundStyle(Color.secondary)
        }
    }
}

#endif
