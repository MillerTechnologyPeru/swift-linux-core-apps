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
/// elsewhere. Those with one for light and one for dark show half of each.
struct WallpaperPicker: View {

    let settings: SettingsModel

    @State private var choices: [WallpaperChoice] = []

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
                ForEach(choices) { choice in
                    WallpaperTile(title: choice.title, isChosen: choice.contains(chosen), action: { choose(choice) }) {
                        ZStack(alignment: .trailing) {
                            Thumbnail(file: choice.light)
                            if let dark = choice.dark {
                                Thumbnail(file: dark)
                                    .frame(width: 52, height: 64, alignment: .trailing)
                                    .clipped()
                            }
                        }
                    }
                    .accessibilityIdentifier("wallpaper-\(choice.light.lastPathComponent)")
                }
            }
            Button("Add Picture…") { isImporting = true }
                .accessibilityIdentifier("add-wallpaper")
        }
        .padding(.vertical, 4)
        .task(id: chosen) { await look(chosen: chosen) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.png, .jpeg]) { result in
            if case let .success(file) = result {
                choose(WallpaperChoice(file))
            }
        }
    }

    @MainActor
    private func look(chosen: URL?) async {
        let found = await Task.detached { Wallpapers.choices(in: Wallpapers.folders(), chosen: chosen) }.value
        if found != choices { choices = found }
    }

    /// Each for its own, or the one for light and dark alike.
    private func choose(_ choice: WallpaperChoice?) {
        settings.set(.wallpaper, to: choice?.light.absoluteString ?? "")
        settings.set(.darkWallpaper, to: (choice?.dark ?? choice?.light)?.absoluteString ?? "")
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

/// Reads pictures small, off the main thread and one after the other: each
/// takes memory for all of it while it's read.
private actor ThumbnailReader {

    static let shared = ThumbnailReader()

    func read(_ file: URL) -> Picture? {
        guard !Task.isCancelled else { return nil }
        return Picture(contentsOf: file, isReduced: true)?.fitting(256)
    }
}

/// A picture read small.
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
        let picture = await ThumbnailReader.shared.read(file)
        guard !Task.isCancelled else { return }
        switch picture {
        case let .png(data): image = Image(pngData: data)
        case let .jpeg(jpeg): image = Image(pixels: jpeg.pixels, width: jpeg.width, height: jpeg.height, bytesPerRow: jpeg.width * 4)
        case nil: image = nil
        }
    }
}

#endif
