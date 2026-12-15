//
//  MediaHandling.swift
//  CoreApps
//

import FilesCore

public extension DesktopValues {

    static let mediaNamespace = "org.gnome.desktop.media-handling"
}

public extension DesktopKey<Bool> {

    /// Whether disks and cards are mounted as they're put in.
    static let mountsMedia = DesktopKey(DesktopValues.mediaNamespace, "automount")

    /// Whether nothing is asked or started then, whatever's on them.
    static let neverAsksAboutMedia = DesktopKey(DesktopValues.mediaNamespace, "autorun-never")
}

public extension DesktopKey<[String]> {

    /// The kinds of media that start their app, that nothing is done
    /// about, and whose folder opens. The others are asked about.
    static let mediaStartingApp = DesktopKey(DesktopValues.mediaNamespace, "autorun-x-content-start-app")

    static let mediaIgnored = DesktopKey(DesktopValues.mediaNamespace, "autorun-x-content-ignore")

    static let mediaOpeningFolder = DesktopKey(DesktopValues.mediaNamespace, "autorun-x-content-open-folder")
}

/// What's done when something with a kind of media on it is put in.
public enum MediaAction: Hashable, Sendable {

    case ask

    case nothing

    case openFolder

    /// The app for the kind starts.
    case startApp
}

public extension DesktopValues {

    /// What's done about a kind of media, or about files like any for nil.
    func action(for kind: MediaKind?) -> MediaAction {
        if self[.neverAsksAboutMedia] == true { return .nothing }
        guard let type = kind?.type else { return .ask }
        if self[.mediaIgnored]?.contains(type) == true { return .nothing }
        if self[.mediaOpeningFolder]?.contains(type) == true { return .openFolder }
        if self[.mediaStartingApp]?.contains(type) == true { return .startApp }
        return .ask
    }

    /// The lists that have something else done about a kind, each with its
    /// key: only those that change.
    func lists(setting action: MediaAction, for kind: MediaKind) -> [(key: DesktopKey<[String]>, types: [String])] {
        let keys: [(DesktopKey<[String]>, MediaAction)] = [
            (.mediaIgnored, .nothing), (.mediaOpeningFolder, .openFolder), (.mediaStartingApp, .startApp),
        ]
        return keys.compactMap { key, keyAction in
            let old = self[key] ?? []
            var new = old.filter { $0 != kind.type }
            if keyAction == action { new.append(kind.type) }
            return Set(new) == Set(old) ? nil : (key, new)
        }
    }
}
