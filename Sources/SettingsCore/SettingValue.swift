//
//  SettingValue.swift
//  CoreApps
//

/// A setting's value as the portal sends it, and as the settings service's
/// `Set` takes it in its variant.
public enum SettingValue: Hashable, Sendable {

    case uint32(UInt32)

    case int32(Int32)

    case string(String)

    case bool(Bool)

    /// `(ddd)`: sRGB components.
    case color(red: Double, green: Double, blue: Double)

    case double(Double)

    /// `as`.
    case strings([String])

    /// `a(ss)`, as GNOME's input sources are.
    case stringPairs([StringPair])

    /// `a(sss)`, as the user's own shortcuts are.
    case stringTriples([StringTriple])

    public struct StringPair: Hashable, Sendable {

        public var first: String

        public var second: String

        public init(_ first: String, _ second: String) {
            self.first = first
            self.second = second
        }
    }

    public struct StringTriple: Hashable, Sendable {

        public var first: String

        public var second: String

        public var third: String

        public init(_ first: String, _ second: String, _ third: String) {
            self.first = first
            self.second = second
            self.third = third
        }
    }
}

public extension SettingKey {

    /// Whether a value has the type this key's values have, so a value
    /// of another type, from a portal that disagrees, is ignored.
    func accepts(_ value: SettingValue) -> Bool {
        switch (self, value) {
        case (.colorScheme, .uint32), (.contrast, .uint32), (.idleDelay, .uint32):
            true
        case (.lockEnabled, .bool), (.effects, .bool):
            true
        case (.accentColor, .color):
            true
        case (.fontName, .string), (.monospaceFontName, .string), (.iconTheme, .string),
             (.cursorTheme, .string), (.buttonLayout, .string):
            true
        case (.cursorSize, .int32):
            true
        default:
            false
        }
    }
}
