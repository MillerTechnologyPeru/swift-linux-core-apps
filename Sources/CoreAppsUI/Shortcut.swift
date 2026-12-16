//
//  Shortcut.swift
//  CoreApps
//

// A guest's host takes its shortcuts from its buttons.
#if Native || Apple

import AppUI

extension View {

    /// Does something when keys are pressed, for what has no button on
    /// screen to put the shortcut on: one in a closed menu isn't there.
    ///
    /// - Parameter isEnabled: Whether the keys do it now. Otherwise they're
    ///   left to whatever else takes them.
    public func onShortcut(
        _ key: KeyEquivalent, modifiers: EventModifiers = .command, isEnabled: Bool = true,
        perform action: @escaping () -> Void
    ) -> some View {
        background {
            Button("", action: action)
                .keyboardShortcut(key, modifiers: modifiers)
                .disabled(!isEnabled)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}

#endif
