//
//  Multitasking.swift
//  CoreApps
//

public extension DesktopValues {

    /// GNOME's window manager's, which has the spaces.
    static let windowsNamespace = "org.gnome.mutter"

    static let windowPreferencesNamespace = "org.gnome.desktop.wm.preferences"

    static let appSwitcherNamespace = "org.gnome.shell.app-switcher"

    static let interfaceNamespace = "org.gnome.desktop.interface"

    /// The dock's, the desktop's own.
    static let dockNamespace = "org.pureswift.cacao.dock"

    /// The parts of the desktop's effects with a setting of their own.
    static let effectsNamespace = "org.pureswift.cacao.effects"
}

public extension DesktopKey<Bool> {

    /// Whether the pointer in the top left corner shows every window.
    static let hasHotCorner = DesktopKey(DesktopValues.interfaceNamespace, "enable-hot-corners")

    /// Whether a window dragged to an edge fills that half of the screen.
    static let tilesAtEdges = DesktopKey(DesktopValues.windowsNamespace, "edge-tiling")

    /// Whether spaces come as they're used.
    static let spacesAreDynamic = DesktopKey(DesktopValues.windowsNamespace, "dynamic-workspaces")

    /// Whether the dock is out of the way until the pointer is at the bottom
    /// of the screen.
    static let hidesDock = DesktopKey(DesktopValues.dockNamespace, "autohide")

    /// Whether what's behind the dock and the menu bar is blurred, while the
    /// desktop has effects.
    static let blursBackground = DesktopKey(DesktopValues.effectsNamespace, "blur")

    /// Whether Command-Tab has only the apps of the space shown.
    static let switchesWithinSpace = DesktopKey(DesktopValues.appSwitcherNamespace, "current-workspace-only")
}

public extension DesktopKey<Int32> {

    /// How many spaces there are when they don't.
    static let spaceCount = DesktopKey(DesktopValues.windowPreferencesNamespace, "num-workspaces")
}

/// The numbers of spaces to choose from.
public enum SpaceCount {

    public static func choices(current: Int32) -> [Int32] {
        let usual = Array(Int32(1)...9)
        return usual.contains(current) || current < 1 ? usual : usual + [current]
    }
}
