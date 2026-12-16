//
//  FontFamily.swift
//  CoreApps
//

import Foundation

/// The faces that share a family name.
public struct FontFamily: Hashable, Sendable, Identifiable {

    public var name: String

    /// The faces, the normal width first, light before bold and upright
    /// before italic.
    public private(set) var faces: [FontFace]

    public var id: String { name }

    public init(name: String, faces: [FontFace]) {
        self.name = name
        self.faces = faces.sorted(by: FontFace.inFamilyOrder)
    }

    /// Groups faces into their families, sorted by name as a person would.
    public static func families(of faces: [FontFace]) -> [FontFamily] {
        Dictionary(grouping: faces, by: \.family)
            .map { FontFamily(name: $0.key, faces: $0.value) }
            .sorted { lhs, rhs in
                switch lhs.name.localizedStandardCompare(rhs.name) {
                case .orderedAscending: true
                case .orderedDescending: false
                case .orderedSame: lhs.name < rhs.name
                }
            }
    }

    /// The face that stands for the family: the upright one of normal width
    /// nearest to regular weight. Where the family is installed as Type 1
    /// fonts too, the newer kind, which says more of itself.
    public var regularFace: FontFace? {
        faces.min { lhs, rhs in
            Self.distanceFromRegular(lhs) < Self.distanceFromRegular(rhs)
        }
    }

    /// What the family looks like: what its regular face does or, where that
    /// one doesn't say, the nearest to it that does.
    public var category: FontCategory? {
        regularFace?.category ?? faces.filter { $0.category != nil }.min { lhs, rhs in
            Self.distanceFromRegular(lhs) < Self.distanceFromRegular(rhs)
        }?.category
    }

    /// Whether the family's characters are all as wide, as in its regular
    /// face.
    public var isFixedWidth: Bool { regularFace?.isFixedWidth ?? false }

    private static func distanceFromRegular(_ face: FontFace) -> Int {
        abs(face.width - 100) * 10_000 + (face.slant == .upright ? 0 : 5_000) + abs(face.weight - 400) * 2
            + (face.format == "Type 1" ? 1 : 0)
    }
}
