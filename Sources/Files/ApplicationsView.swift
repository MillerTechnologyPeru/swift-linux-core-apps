//
//  ApplicationsView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation
#if Native
import CacaoIconTheme
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The installed apps, kept current as apps are installed and removed,
/// with their icons.
@MainActor
final class ApplicationsModel: ObservableObject {

    static let shared = ApplicationsModel()

    /// The apps lists of apps show, by name.
    @Published private(set) var apps: [Application] = []

    /// Counts the icons read, so the views drawing them are evaluated
    /// again when one arrives.
    @Published private(set) var iconsLoaded = 0

    private var icons: [String: Image?] = [:]

    private var watcher: FolderWatcher?

    private init() {
        reload()
        let folders = Applications.folders()
        watcher = FolderWatcher(folders: folders) { [weak self] in
            let apps = Self.read(folders)
            Task { @MainActor in self?.apps = apps }
        }
    }

    private func reload() {
        apps = Self.read(Applications.folders())
    }

    nonisolated private static func read(_ folders: [URL]) -> [Application] {
        Applications.installed(in: folders).filter { $0.isShown() }
    }

    /// An app's icon, or nil while it's read or when it has none.
    func icon(for app: Application, size: Int) -> Image? {
        guard let name = app.icon else { return nil }
        let key = "\(name)@\(size)"
        if let icon = icons[key] {
            return icon
        }
        icons[key] = .some(nil)
        Task {
            let data = await Task.detached(priority: .utility) {
                Self.iconData(named: name, size: size)
            }.value
            guard let image = data.flatMap(Self.decode) else { return }
            icons[key] = image
            iconsLoaded += 1
        }
        return nil
    }

    /// The desktop's theme, then GNOME's for what it doesn't have, each
    /// with the themes it inherits and hicolor after.
    #if Native
    nonisolated private static let themes: [IconTheme] = {
        let name = Applications.iconThemeName()
        return [IconTheme(name: name)] + (name == "Adwaita" ? [] : [IconTheme(name: "Adwaita")])
    }()
    #endif

    /// An icon as a PNG's contents, near a size in pixels, as the Cacao
    /// shell finds one: a PNG anywhere in the themes, `pixmaps` included,
    /// before an SVG, which is drawn where gdk-pixbuf can draw it.
    nonisolated private static func iconData(named name: String, size: Int) -> Data? {
        #if Native
        for fallbacks in [false, true] {
            for theme in themes {
                if let icon = theme.icon(named: name, size: size, fallbacks: fallbacks),
                   let data = FileManager.default.contents(atPath: icon.path) {
                    return data
                }
            }
        }
        for fallbacks in [false, true] {
            for theme in themes {
                if let vector = theme.icon(named: name, size: size, formats: [.svg], fallbacks: fallbacks),
                   let png = RenderedIcons.png(ofSVG: vector.path, pixels: size) {
                    return png
                }
            }
        }
        return nil
        #else
        return nil
        #endif
    }

    private static func decode(_ data: Data) -> Image? {
        #if Native
        Image(pngData: data)
        #elseif canImport(UIKit)
        UIImage(data: data).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        NSImage(data: data).map { Image(nsImage: $0) }
        #else
        nil
        #endif
    }
}

/// Every installed app, as a folder shows its items: the Finder's
/// Applications, made from desktop entries.
struct ApplicationsView: View {

    @Binding var path: [Place]

    @EnvironmentObject private var model: FilesModel

    @ObservedObject private var applications = ApplicationsModel.shared

    @State private var searchText = ""

    /// The app whose details are shown.
    @State private var shownInfo: Application?

    var body: some View {
        let found = applications.apps.filter { $0.matches(search: searchText) }
        return content(found)
            .navigationTitle("Applications")
            .searchable(text: $searchText, prompt: Text("Search apps"))
            .sheet(item: $shownInfo) { app in
                ApplicationInfoView(app: app) { shownInfo = nil }
            }
    }

    @ViewBuilder
    private func content(_ apps: [Application]) -> some View {
        if apps.isEmpty {
            if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                EmptyState("No Apps", message: "Apps that are installed are listed here.")
            } else {
                EmptyState("No Results", message: "No app matches.")
            }
        } else if model.showsGrid {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 12) {
                    ForEach(apps) { app in
                        cell(for: app) {
                            VStack(spacing: 6) {
                                AppIcon(app: app, side: 48)
                                    .frame(height: 52)
                                Text(app.name)
                                    .font(.caption)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .top)
                        }
                    }
                }
                .padding(12)
            }
        } else {
            List {
                ForEach(apps) { app in
                    cell(for: app) {
                        HStack(spacing: 12) {
                            AppIcon(app: app, side: 24)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name)
                                    .lineLimit(1)
                                if let detail = app.comment ?? app.genericName {
                                    Text(detail)
                                        .font(.caption)
                                        .foregroundStyle(Color.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: Metrics.minimumTarget - 8)
                    }
                }
            }
        }
    }

    /// An app as a button that opens it, with its menu.
    private func cell<Label: View>(for app: Application, @ViewBuilder label: () -> Label) -> some View {
        Button {
            open(app)
        } label: {
            label()
        }
        .plainButton()
        .contextMenu {
            Button("Open") { open(app) }
            Divider()
            Button("Show in Enclosing Folder") {
                path.append(.folder(app.file.deletingLastPathComponent()))
            }
            Button("Get Info") { shownInfo = app }
            if app.isRemovable {
                Divider()
                Button("Move to Trash", role: .destructive) { model.trash([app.file]) }
            }
        }
    }

    private func open(_ app: Application) {
        model.attempt { try Applications.launch(app) }
    }
}

/// An app's icon from the icon theme, or a symbol until it's read or
/// when it has none.
struct AppIcon: View {

    let app: Application

    let side: CGFloat

    @ObservedObject private var applications = ApplicationsModel.shared

    var body: some View {
        // Reading the count has an icon's arrival show.
        let _ = applications.iconsLoaded
        if let image = applications.icon(for: app, size: Int(side * 2)) {
            image
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
        } else {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: side * 0.75))
                .foregroundStyle(Color.secondary)
                .frame(width: side, height: side)
        }
    }
}

/// What an app is: its name, what starts it, where it came from, and its
/// entry's file.
struct ApplicationInfoView: View {

    let app: Application

    let done: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        AppIcon(app: app, side: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                                .font(.headline)
                            if let comment = app.comment {
                                Text(comment)
                                    .font(.caption)
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }
                Section {
                    row("Command", app.commandLine?.joined(separator: " ") ?? "None")
                    if app.terminal {
                        row("Runs In", "A terminal")
                    }
                    row("Installed By", source)
                    row("Entry", app.file.path)
                }
            }
            .navigationTitle("Info")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
        }
    }

    private var source: String {
        switch app.source {
        case .system: "The system"
        case .user: "You"
        case .flatpak: "Flatpak"
        case .appRuntime: "AppRuntime"
        }
    }
}

#endif
