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

    /// Its top left corner among the screens, in points.
    public var x: Int

    public var y: Int

    /// Its size there, as it's turned.
    public var width: Int

    public var height: Int

    /// Pictures in a thousand seconds, or 0 when it doesn't say.
    public var refresh: Int

    /// What it can show, or empty when it doesn't say.
    public var modes: [DisplayMode]

    public var isOn: Bool

    /// Whether the menu bar and the dock are on it.
    public var isMain: Bool

    /// The connector's name of the screen it shows the same as.
    public var mirrored: String?

    public var variableRefresh: VariableRefresh

    /// Whether Night Light can warm it.
    public var canBeTinted: Bool

    /// Whether the window server says where it is and what it shows, and
    /// changes that: one from before it did only turns and scales.
    public var canBeArranged: Bool

    public var id: String { name }

    public init(
        name: String,
        model: String = "",
        pixelWidth: Int,
        pixelHeight: Int,
        rotation: DisplayRotation = .none,
        scale: Double = 1,
        scaleChoices: [Double] = [1],
        automaticScale: Double = 1,
        x: Int = 0,
        y: Int = 0,
        width: Int = 0,
        height: Int = 0,
        refresh: Int = 0,
        modes: [DisplayMode] = [],
        isOn: Bool = true,
        isMain: Bool = false,
        mirrored: String? = nil,
        variableRefresh: VariableRefresh = .unavailable,
        canBeTinted: Bool = false,
        canBeArranged: Bool = false
    ) {
        self.name = name
        self.model = model
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.rotation = rotation
        self.scale = scale
        self.scaleChoices = scaleChoices
        self.automaticScale = automaticScale
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.refresh = refresh
        self.modes = modes
        self.isOn = isOn
        self.isMain = isMain
        self.mirrored = mirrored
        self.variableRefresh = variableRefresh
        self.canBeTinted = canBeTinted
        self.canBeArranged = canBeArranged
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
