//
//  Display.swift
//  CoreApps
//

/// How far a screen's picture is turned, clockwise, in degrees.
public enum DisplayRotation: UInt32, CaseIterable, Hashable, Sendable, Identifiable {

    case none = 0

    case clockwise = 90

    case half = 180

    case counterclockwise = 270

    public var id: UInt32 { rawValue }

    public var title: String {
        switch self {
        case .none: "Standard"
        case .clockwise: "90° Clockwise"
        case .half: "Upside Down"
        case .counterclockwise: "90° Counterclockwise"
        }
    }
}

/// A screen, as the window server has it arranged.
public struct Display: Hashable, Sendable, Identifiable {

    /// The connector's name, such as `eDP-1`, which the window server
    /// knows the screen by.
    public var name: String

    /// Its maker and model, or empty when it doesn't say.
    public var model: String

    /// Its size in pixels, as it is before it's turned.
    public var pixelWidth: Int

    public var pixelHeight: Int

    public var rotation: DisplayRotation

    /// Pixels to a point: the larger, the larger everything is.
    public var scale: Double

    /// The scales it can have, smallest first.
    public var scaleChoices: [Double]

    /// The one it has unless another is chosen, which the window server
    /// picks from the screen's size.
    public var automaticScale: Double

    public var id: String { name }

    public init(
        name: String,
        model: String = "",
        pixelWidth: Int,
        pixelHeight: Int,
        rotation: DisplayRotation = .none,
        scale: Double = 1,
        scaleChoices: [Double] = [1],
        automaticScale: Double = 1
    ) {
        self.name = name
        self.model = model
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.rotation = rotation
        self.scale = scale
        self.scaleChoices = scaleChoices
        self.automaticScale = automaticScale
    }

    /// Whether it's the computer's own, by the kind of connector it's on.
    public var isBuiltIn: Bool {
        ["eDP-", "LVDS-", "DSI-"].contains { name.hasPrefix($0) }
    }

    public var title: String {
        if isBuiltIn {
            return "Built-in Display"
        }
        return model.isEmpty ? name : model
    }

    /// Its connector, unless the title is that already, and its pixels.
    public var detail: String {
        let size = "\(pixelWidth) × \(pixelHeight) pixels"
        return title == name ? size : "\(name), \(size)"
    }

    /// The scales to choose from: those it can have, and the one it has
    /// when that's another, as an app that arranges screens may give it.
    public var scales: [Double] {
        scaleChoices.contains(scale) ? scaleChoices : (scaleChoices + [scale]).sorted()
    }

    /// A scale in a menu, such as `150%`, saying which is the screen's own.
    public func title(ofScale scale: Double) -> String {
        let percent = "\(Int((scale * 100).rounded()))%"
        return scale == automaticScale && scaleChoices.count > 1 ? "\(percent) (Recommended)" : percent
    }
}
