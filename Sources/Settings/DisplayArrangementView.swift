//
//  DisplayArrangementView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import SettingsCore

/// The screens as they stand beside one another, each dragged to where it
/// is on the desk.
struct DisplayArrangementView: View {

    let displays: [Display]

    let move: (Display, _ to: (x: Double, y: Double)) -> Void

    @State private var dragged: (name: String, by: CGSize)?

    private static let height: CGFloat = 220

    /// How much of the view they fill, so there's room to drag one to
    /// another's far side.
    private static let filled = 0.6

    var body: some View {
        GeometryReader { geometry in
            let frame = Frame(displays, in: geometry.size, filled: Self.filled)
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.12))
                ForEach(displays) { display in
                    screen(display, in: frame)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .frame(height: Self.height)
        .accessibilityIdentifier("display-arrangement")
    }

    private func screen(_ display: Display, in frame: Frame) -> some View {
        let offset = dragged?.name == display.name ? dragged!.by : .zero
        let rect = frame.rect(of: display)
        return VStack(spacing: 2) {
            Text(display.title)
                .font(.footnote)
                .lineLimit(2)
            if display.isMain {
                Text("Main")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        }
        .padding(4)
        .frame(width: rect.width, height: rect.height)
        .background(Color.accentColor.opacity(offset == .zero ? 0.3 : 0.5))
        .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { dragged = (display.name, $0.translation) }
                .onEnded { value in
                    dragged = nil
                    move(display, (
                        Double(display.x) + Double(value.translation.width / frame.scale),
                        Double(display.y) + Double(value.translation.height / frame.scale)
                    ))
                }
        )
        .position(x: rect.midX + offset.width, y: rect.midY + offset.height)
        .accessibilityIdentifier("arranged-\(display.name)")
    }

    /// Where the screens' points are in the view.
    private struct Frame {

        let scale: CGFloat

        private let origin: CGPoint

        init(_ displays: [Display], in size: CGSize, filled: Double) {
            let left = displays.map(\.x).min() ?? 0
            let top = displays.map(\.y).min() ?? 0
            let width = CGFloat(max(1, (displays.map { $0.x + $0.width }.max() ?? 1) - left))
            let height = CGFloat(max(1, (displays.map { $0.y + $0.height }.max() ?? 1) - top))
            scale = max(0.001, min(size.width * filled / width, size.height * filled / height))
            origin = CGPoint(
                x: (size.width - width * scale) / 2 - CGFloat(left) * scale,
                y: (size.height - height * scale) / 2 - CGFloat(top) * scale
            )
        }

        func rect(of display: Display) -> CGRect {
            CGRect(
                x: origin.x + CGFloat(display.x) * scale,
                y: origin.y + CGFloat(display.y) * scale,
                width: CGFloat(display.width) * scale,
                height: CGFloat(display.height) * scale
            )
        }
    }
}

#endif
