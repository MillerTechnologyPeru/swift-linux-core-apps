//
//  FontWeightScale.swift
//  CoreApps
//

/// Font systems' own measures of weight, as OpenType weight classes.
enum FontWeightScale {

    /// fontconfig's weight, from 0 to 215, as fontconfig converts it.
    static func openType(fontconfig weight: Double) -> Int {
        interpolate(weight, along: [
            (0, 100), (40, 200), (50, 300), (55, 350), (75, 380), (80, 400),
            (100, 500), (180, 600), (200, 700), (205, 800), (210, 900), (215, 1000),
        ])
    }

    /// Core Text's weight trait, from -1 to 1, by the constants it has for
    /// the system font's weights.
    static func openType(coreText weight: Double) -> Int {
        interpolate(weight, along: [
            (-0.8, 100), (-0.6, 200), (-0.4, 300), (0, 400), (0.23, 500),
            (0.3, 600), (0.4, 700), (0.56, 800), (0.62, 900), (1, 1000),
        ])
    }

    private static func interpolate(_ value: Double, along points: [(Double, Double)]) -> Int {
        guard let first = points.first, let last = points.last else { return 400 }
        if value <= first.0 { return Int(first.1) }
        for (lower, upper) in zip(points, points.dropFirst()) where value <= upper.0 {
            return Int((lower.1 + (value - lower.0) / (upper.0 - lower.0) * (upper.1 - lower.1)).rounded())
        }
        return Int(last.1)
    }
}
