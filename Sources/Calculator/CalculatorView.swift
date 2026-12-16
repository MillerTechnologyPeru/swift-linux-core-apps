//
//  CalculatorView.swift
//  CoreApps
//

import AppUI
import CoreAppsUI
import CalculatorCore

/// The calculator's screen: what it shows, above its keys.
public struct CalculatorView: View {

    @State private var calculator = CalculatorCore.Calculator()

    public init() { }

    public var body: some View {
        VStack(spacing: Metrics.keySpacing) {
            HStack {
                Spacer()
                Text(calculator.display)
                    .font(.system(size: 56, weight: .light))
                    .lineLimit(1)
                    .accessibilityIdentifier("display")
            }
            .frame(minHeight: 96, maxHeight: .infinity, alignment: .bottomTrailing)
            row([
                (calculator.clearsEntry ? "C" : "AC", .secondary, .clear, "clear", .escape),
                ("±", .secondary, .negate, "negate", nil),
                ("%", .secondary, .percent, "percent", "%"),
                ("÷", .primary, .operation(.divide), "divide", "/"),
            ])
            row([
                ("7", .standard, .digit(7), "7", "7"),
                ("8", .standard, .digit(8), "8", "8"),
                ("9", .standard, .digit(9), "9", "9"),
                ("×", .primary, .operation(.multiply), "multiply", "*"),
            ])
            row([
                ("4", .standard, .digit(4), "4", "4"),
                ("5", .standard, .digit(5), "5", "5"),
                ("6", .standard, .digit(6), "6", "6"),
                ("−", .primary, .operation(.subtract), "subtract", "-"),
            ])
            row([
                ("1", .standard, .digit(1), "1", "1"),
                ("2", .standard, .digit(2), "2", "2"),
                ("3", .standard, .digit(3), "3", "3"),
                ("+", .primary, .operation(.add), "add", "+"),
            ])
            row([
                ("←", .standard, .delete, "delete", .delete),
                ("0", .standard, .digit(0), "0", "0"),
                (".", .standard, .decimalPoint, "decimal", "."),
                ("=", .primary, .equals, "equals", "="),
            ])
        }
        .padding(Metrics.screenPadding)
        #if Native || Apple
        .background { otherKeys }
        #endif
    }

    #if Native || Apple
    /// The other keys of a keyboard that type what the calculator's do.
    /// Cacao tells a key by its sign without Shift, which for these signs
    /// is another: those of most keyboards are here.
    private static let others: [(key: KeyEquivalent, modifiers: EventModifiers, press: CalculatorCore.Calculator.Key)] = {
        var keys: [(KeyEquivalent, EventModifiers, CalculatorCore.Calculator.Key)] = [
            (.return, [], .equals), (",", [], .decimalPoint), ("x", [], .operation(.multiply)),
        ]
        #if Native
        keys += [
            ("=", .shift, .operation(.add)), ("8", .shift, .operation(.multiply)), ("+", .shift, .operation(.multiply)),
            ("7", .shift, .operation(.divide)), ("5", .shift, .percent), ("0", .shift, .equals),
        ]
        #endif
        return keys
    }()

    private var otherKeys: some View {
        ZStack {
            ForEach(0..<Self.others.count, id: \.self) { index in
                let other = Self.others[index]
                Color.clear.onShortcut(other.key, modifiers: other.modifiers) { calculator.press(other.press) }
            }
        }
        .accessibilityHidden(true)
    }
    #endif

    private typealias KeySpec = (title: String, prominence: KeyProminence, key: CalculatorCore.Calculator.Key, identifier: String, shortcut: KeyEquivalent?)

    /// A row of four keys, each as wide as the others.
    private func row(_ keys: [KeySpec]) -> some View {
        HStack(spacing: Metrics.keySpacing) {
            // A row's keys never change, so the range is constant; and a
            // guest, in Embedded Swift, has no key paths for `id: \.self`.
            ForEach(0..<keys.count) { index in
                let spec = keys[index]
                KeyButton(spec.title, prominence: spec.prominence, identifier: spec.identifier) {
                    calculator.press(spec.key)
                }
                .keyboardShortcut(spec.shortcut.map { KeyboardShortcut($0, modifiers: []) })
            }
        }
        .frame(maxHeight: .infinity)
    }
}
