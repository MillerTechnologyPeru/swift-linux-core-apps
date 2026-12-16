//
//  FontFilter.swift
//  CoreApps
//

/// Which families to list, by how they look.
public struct FontFilter: Hashable, Sendable {

    /// The category to list, or `nil` for any, with the fonts of none.
    public var category: FontCategory?

    /// Whether only fonts whose characters are all as wide are listed.
    public var isFixedWidth: Bool

    public init(category: FontCategory? = nil, isFixedWidth: Bool = false) {
        self.category = category
        self.isFixedWidth = isFixedWidth
    }

    /// Whether every family is listed.
    public var isEmpty: Bool { category == nil && !isFixedWidth }

    public func matches(_ family: FontFamily) -> Bool {
        (category == nil || family.category == category) && (!isFixedWidth || family.isFixedWidth)
    }

    /// The families that are listed, each whole.
    public func filter(_ families: [FontFamily]) -> [FontFamily] {
        isEmpty ? families : families.filter(matches)
    }
}
