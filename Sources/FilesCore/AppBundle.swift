//
//  AppBundle.swift
//  CoreApps
//

import Foundation

/// An app's bundle in a folder, such as `/data/apps`: a `<id>.app` folder,
/// or a link to one, holding either
///
/// - `manifest.json`, an app that's a program (format version 1, as
///   Calculator, Files and Settings install), started by its `run.sh`; or
/// - `Info.plist`, an AppRuntime guest, started in LinuxAppRuntime's runner.
///
/// It's listed as the app, by its name, and opening it starts it.
public struct AppBundle: Hashable, Sendable {

    public enum Format: Hashable, Sendable {
        /// `manifest.json` and `run.sh`.
        case program
        /// `Info.plist`, for `linux-app-host`.
        case guest
    }

    public var url: URL

    public var format: Format

    /// The app's name: "Calculator" for `org.pureswift.calculator.app`.
    public var name: String

    /// The bundle at `url`, or `nil` when it isn't one.
    public init?(url: URL) {
        guard url.pathExtension.lowercased() == "app" else { return nil }
        let files = FileManager.default
        let manifest = url.appendingPathComponent("manifest.json")
        let plist = url.appendingPathComponent("Info.plist")
        let fallback = url.deletingPathExtension().lastPathComponent
        if files.fileExists(atPath: manifest.path) {
            let object = (try? Data(contentsOf: manifest))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            self.init(url: url, format: .program, name: Self.nonEmpty(object?["name"]) ?? fallback)
        } else if files.fileExists(atPath: plist.path) {
            let object = (try? Data(contentsOf: plist))
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
            let name = Self.nonEmpty(object?["CFBundleDisplayName"]) ?? Self.nonEmpty(object?["CFBundleName"])
            self.init(url: url, format: .guest, name: name ?? fallback)
        } else {
            return nil
        }
    }

    public init(url: URL, format: Format, name: String) {
        self.url = url
        self.format = format
        self.name = name
    }

    private static func nonEmpty(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The program that starts the app, and its arguments.
    ///
    /// - Throws: When a guest's runner, `linux-app-host`, isn't installed.
    public func command(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> (program: URL, arguments: [String]) {
        switch format {
        case .program:
            return (url.appendingPathComponent("run.sh"), [])
        case .guest:
            guard let runner = FileOpener.find("linux-app-host", environment: environment) else {
                throw FileOperations.Failure.unsupported("“\(name)” needs LinuxAppRuntime's runner, linux-app-host, which isn't installed.")
            }
            return (runner, [url.path])
        }
    }

    /// Starts the app.
    public func launch() throws {
        #if os(Linux)
        let command = try command()
        try FileOpener.run(command.program, command.arguments)
        #else
        throw FileOperations.Failure.unsupported("“\(name)” runs on Linux.")
        #endif
    }
}
