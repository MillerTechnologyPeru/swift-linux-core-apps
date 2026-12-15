//
//  Sound.swift
//  CoreApps
//

/// The sound server's devices, the apps making sound, and how loud each
/// is.
public struct SoundState: Hashable, Sendable {

    /// Whether a sound server runs.
    public var isAvailable = false

    public var outputs: [SoundDevice] = []

    public var inputs: [SoundDevice] = []

    /// The names of the devices sound goes to and comes from.
    public var defaultOutput = ""

    public var defaultInput = ""

    public var streams: [SoundStream] = []

    /// How loud alerts are, when the server keeps that.
    public var alerts: SoundLevel?

    public init() { }

    public var output: SoundDevice? { outputs.first { $0.name == defaultOutput } }

    public var input: SoundDevice? { inputs.first { $0.name == defaultInput } }

    /// The apps making sound, each once, by name.
    public var apps: [SoundApp] {
        var apps: [SoundApp] = []
        for stream in streams {
            if let index = apps.firstIndex(where: { $0.id == stream.appKey }) {
                apps[index].streams.append(stream)
            } else {
                apps.append(SoundApp(id: stream.appKey, name: stream.appName, streams: [stream]))
            }
        }
        return apps.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }
}

public struct SoundLevel: Hashable, Sendable {

    /// 1 is full. An output can go to half as much again.
    public var volume: Double

    public var isMuted: Bool

    public init(volume: Double, isMuted: Bool = false) {
        self.volume = volume
        self.isMuted = isMuted
    }
}

/// Something sound goes to or comes from.
public struct SoundDevice: Hashable, Sendable, Identifiable {

    /// A port or a profile.
    public struct Choice: Hashable, Sendable, Identifiable {

        public var name: String

        public var title: String

        /// False for a jack with nothing plugged in.
        public var isAvailable: Bool

        public var id: String { name }

        public init(name: String, title: String, isAvailable: Bool = true) {
            self.name = name
            self.title = title
            self.isAvailable = isAvailable
        }
    }

    public var name: String

    public var title: String

    /// Its icon's name, such as `audio-headphones`, or empty.
    public var icon: String

    public var level: SoundLevel

    /// From -1 to 1, or `nil` without the speakers for it: left to right,
    /// back to front, and no subwoofer to nothing but.
    public var balance: Double?

    public var fade: Double?

    public var subwoofer: Double?

    /// What each of its speakers is called.
    public var channels: [String]

    public var ports: [Choice]

    public var port: String

    /// The card it's on, and the ways the card can be used.
    public var card: String

    public var profiles: [Choice]

    public var profile: String

    public var id: String { name }

    public init(
        name: String,
        title: String,
        icon: String = "",
        level: SoundLevel = SoundLevel(volume: 1),
        balance: Double? = nil,
        fade: Double? = nil,
        subwoofer: Double? = nil,
        channels: [String] = [],
        ports: [Choice] = [],
        port: String = "",
        card: String = "",
        profiles: [Choice] = [],
        profile: String = ""
    ) {
        self.name = name
        self.title = title
        self.icon = icon
        self.level = level
        self.balance = balance
        self.fade = fade
        self.subwoofer = subwoofer
        self.channels = channels
        self.ports = ports
        self.port = port
        self.card = card
        self.profiles = profiles
        self.profile = profile
    }

    /// The profiles worth choosing between: those that can be used now,
    /// and the one that is.
    public var usableProfiles: [Choice] {
        profiles.filter { $0.isAvailable || $0.name == profile }
    }
}

/// A place to play sound through or record with: a device, or one of its
/// ports where it has more than one.
public struct SoundPlace: Hashable, Sendable, Identifiable {

    public var device: String

    /// `nil` for a device with nothing to choose between.
    public var port: String?

    public var title: String

    public var id: String { "\(device) \(port ?? "")" }

    /// The places of some devices. A port with nothing plugged in isn't
    /// one, unless it's in use.
    public static func places(of devices: [SoundDevice]) -> [SoundPlace] {
        devices.flatMap { device -> [SoundPlace] in
            let ports = device.ports.filter { $0.isAvailable || $0.name == device.port }
            guard !ports.isEmpty else {
                return [SoundPlace(device: device.name, port: nil, title: device.title)]
            }
            return ports.map {
                SoundPlace(device: device.name, port: $0.name, title: "\($0.title) – \(device.title)")
            }
        }
    }

    /// The place a device is used through now.
    public static func current(of device: SoundDevice) -> SoundPlace? {
        let places = places(of: [device])
        return places.first { $0.port == device.port } ?? places.first
    }
}

/// Sound an app is playing.
public struct SoundStream: Hashable, Sendable {

    public var index: UInt32

    public var appName: String

    /// The app's ID, or empty for one that gives none.
    public var appID: String

    public var level: SoundLevel

    public init(index: UInt32, appName: String, appID: String = "", level: SoundLevel = SoundLevel(volume: 1)) {
        self.index = index
        self.appName = appName
        self.appID = appID
        self.level = level
    }

    var appKey: String { appID.isEmpty ? appName : appID }
}

/// An app making sound, with everything it's playing.
public struct SoundApp: Hashable, Sendable, Identifiable {

    public var id: String

    public var name: String

    public var streams: [SoundStream]

    /// As loud as its loudest, and muted when all of it is.
    public var level: SoundLevel {
        SoundLevel(
            volume: streams.map(\.level.volume).max() ?? 0,
            isMuted: streams.allSatisfy(\.level.isMuted)
        )
    }
}

/// The sound a notification makes. swift-linux-shell's menu bar plays
/// them, and plays one that's just been chosen.
public enum AlertSound: String, CaseIterable, SettingRepresentable {

    case chime

    case drop

    case click

    case hum

    public var title: String {
        switch self {
        case .chime: "Chime"
        case .drop: "Drop"
        case .click: "Click"
        case .hum: "Hum"
        }
    }
}

public extension DesktopKey<Bool> {

    static let eventSounds = DesktopKey(DesktopValues.soundNamespace, "event-sounds")

    /// Whether the volume goes past full.
    static let louderThanFull = DesktopKey(DesktopValues.soundNamespace, "allow-volume-above-100-percent")
}

public extension DesktopKey<AlertSound> {

    static let alertSound = DesktopKey("org.pureswift.cacao.sound", "alert")
}
