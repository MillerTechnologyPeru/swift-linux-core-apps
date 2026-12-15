//
//  WallpaperPicker.swift
//  CoreApps
//

// Files draws the desktop in Cacao's host only.
#if Native

import AppUI
import CoreAppsUI
import FilesCore
import Foundation
import SettingsCore

/// The pictures the desktop can have behind it, small, and one from
/// elsewhere.
struct WallpaperPicker: View {

    let settings: SettingsModel

    @State private var pictures: [URL] = []

    @State private var isImporting = false

    var body: some View {
        let chosen = Wallpapers.file(settings.appearance.values[.wallpaper])
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 12) {
                WallpaperTile(title: "Cacao", isChosen: chosen == nil, action: { choose(nil) }) {
                    LinearGradient(
                        gradient: Gradient(colors: [Color.accentColor.opacity(0.7), Color.secondary.opacity(0.3)]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .accessibilityIdentifier("wallpaper-none")
                ForEach(pictures, id: \.self) { file in
                    WallpaperTile(title: file.deletingPathExtension().lastPathComponent, isChosen: file.path == chosen?.path, action: { choose(file) }) {
                        Thumbnail(file: file)
                    }
                    .accessibilityIdentifier("wallpaper-\(file.lastPathComponent)")
                }
            }
            Button("Add Picture…") { isImporting = true }
                .accessibilityIdentifier("add-wallpaper")
        }
        .padding(.vertical, 4)
        .task(id: chosen) { await look(chosen: chosen) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.png, .jpeg]) { result in
            if case let .success(file) = result {
                choose(file)
            }
        }
    }

    @MainActor
    private func look(chosen: URL?) async {
        let found = await Task.detached { Wallpapers.list(in: Wallpapers.folders(), chosen: chosen) }.value
        if found != pictures { pictures = found }
    }

    /// For light and dark alike.
    private func choose(_ file: URL?) {
        let uri = file?.absoluteString ?? ""
        settings.set(.wallpaper, to: uri)
        settings.set(.darkWallpaper, to: uri)
    }
}

/// A wallpaper in miniature, with its name, ringed when it's the one.
private struct WallpaperTile<Content: View>: View {

    let title: String

    let isChosen: Bool

    let action: () -> Void

    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                content
                    .frame(width: 104, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isChosen ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: isChosen ? 3 : 1)
                    )
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(isChosen ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .frame(width: 104)
            }
            .contentShape(Rectangle())
        }
        .plainButton()
    }
}

/// A picture read small, off the main thread.
private struct Thumbnail: View {

    let file: URL

    @State private var image: Image?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                image
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: 104, height: 64)
        .clipped()
        .task(id: file) { await read() }
    }

    @MainActor
    private func read() async {
        let file = file
        let picture = await Task.detached(priority: .utility) { Picture(contentsOf: file, isReduced: true) }.value
        switch picture {
        case let .png(data): image = Image(pngData: data)
        case let .jpeg(jpeg): image = Image(pixels: jpeg.pixels, width: jpeg.width, height: jpeg.height, bytesPerRow: jpeg.width * 4)
        case nil: image = nil
        }
    }
}

#endif
