//
//  LaunchTarget.swift
//  CoreApps
//

import Foundation

/// What the file manager is started to show, from its command line: how
/// another program, such as the dock, shows a folder, the trash or the
/// installed apps in it.
public enum LaunchTarget: Hashable, Sendable {

    /// A folder that exists.
    case folder(URL)

    /// The trash: `--trash`, or the `trash:` location other file managers
    /// take, as in `trash:///`.
    case trash

    /// Every installed app: `--applications`, or `applications:///`.
    case applications

    /// The target the arguments after the program's name ask for, or `nil`
    /// when they name none: the first that isn't an option, when it's the
    /// trash, the apps or a folder that exists.
    public init?(
        arguments: [String],
        isDirectory: (URL) -> Bool = LaunchTarget.isDirectory
    ) {
        if arguments.contains("--trash") {
            self = .trash
            return
        }
        if arguments.contains("--applications") {
            self = .applications
            return
        }
        guard let argument = arguments.first(where: { !$0.hasPrefix("-") }) else {
            return nil
        }
        if argument.hasPrefix("trash:") {
            // Only the trash itself, not something in it.
            guard argument.dropFirst("trash:".count).allSatisfy({ $0 == "/" }) else {
                return nil
            }
            self = .trash
            return
        }
        if argument.hasPrefix("applications:") {
            guard argument.dropFirst("applications:".count).allSatisfy({ $0 == "/" }) else {
                return nil
            }
            self = .applications
            return
        }
        var path = argument
        if argument.hasPrefix("file://"), let named = URL(string: argument), named.isFileURL {
            path = named.path
        }
        let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        guard isDirectory(url) else {
            return nil
        }
        self = .folder(url)
    }

    /// Whether a URL is a folder that exists.
    public static func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
