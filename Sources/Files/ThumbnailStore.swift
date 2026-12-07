//
//  ThumbnailStore.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The small pictures of files, read once each and kept while there's
/// room: an image from its own file, anything else from the desktop's
/// thumbnail cache when another program has put one there.
@MainActor
final class ThumbnailStore: ObservableObject {

    static let shared = ThumbnailStore()

    /// Counts the pictures read, so the views drawing them are evaluated
    /// again when one arrives.
    @Published private(set) var loaded = 0

    /// A file as it was when its picture was read: changed, it's read
    /// again.
    private struct Key: Hashable {
        var url: URL
        var modified: Date?
        var size: Int64?
    }

    private enum Entry {
        case loading
        case none
        case image(Image)
    }

    private var entries: [Key: Entry] = [:]

    /// The keys, oldest first, to forget from.
    private var order: [Key] = []

    private let limit = 400

    private let cacheDirectory = Thumbnails.cacheDirectory()

    /// The image formats drawn from their own files.
    nonisolated static let formats: Set<String> = {
        #if Native
        // Cacao decodes PNG; the other formats wait for decoders.
        ["png"]
        #else
        ["png", "jpg", "jpeg", "gif", "heic", "heif", "bmp", "tiff"]
        #endif
    }()

    /// The kinds of file that can have a picture: images, and what
    /// thumbnailers make pictures of.
    private static let kinds: Set<FileKind> = [.image, .video, .document]

    /// An item's picture, or `nil` when it has none or it hasn't been read
    /// yet, which it then is, off the main thread.
    func image(for item: FileItem) -> Image? {
        guard Self.kinds.contains(item.kind) else {
            return nil
        }
        let key = Key(url: item.url, modified: item.modified, size: item.size)
        switch entries[key] {
        case let .image(image):
            return image
        case .loading, .none?:
            return nil
        case nil:
            break
        }
        entries[key] = .loading
        order.append(key)
        if order.count > limit {
            entries[order.removeFirst()] = nil
        }
        let directory = cacheDirectory
        let formats = Self.formats
        Task {
            let data = await Task.detached(priority: .utility) {
                Thumbnails.data(for: item, formats: formats, cacheDirectory: directory)
            }.value
            // Forgotten meanwhile, it isn't wanted any more.
            guard entries[key] != nil else { return }
            if let image = data.flatMap(Self.decode) {
                entries[key] = .image(image)
                loaded += 1
            } else {
                entries[key] = Entry.none
            }
        }
        return nil
    }

    private static func decode(_ data: Data) -> Image? {
        #if Native
        Thumbnails.isPNG(data) ? Image(pngData: data) : nil
        #elseif canImport(UIKit)
        UIImage(data: data).map { Image(uiImage: $0) }
        #elseif canImport(AppKit)
        NSImage(data: data).map { Image(nsImage: $0) }
        #else
        nil
        #endif
    }
}

/// What stands for a file or folder: its picture when it has one, else
/// the symbol of its kind.
struct FileIcon: View {

    let item: FileItem

    /// The square a picture fills.
    let side: CGFloat

    /// The symbol's size, when it isn't the text's.
    var symbolSize: CGFloat?

    @ObservedObject private var thumbnails = ThumbnailStore.shared

    var body: some View {
        // Reading the count has a picture's arrival show.
        let _ = thumbnails.loaded
        if let image = thumbnails.image(for: item) {
            image
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipped()
                .accessibilityIdentifier("thumbnail")
        } else if let symbolSize {
            Image(systemName: item.kind.symbolName)
                .font(.system(size: symbolSize))
                .foregroundStyle(item.isFolder ? Color.accentColor : Color.secondary)
        } else {
            Image(systemName: item.kind.symbolName)
                .foregroundStyle(item.isFolder ? Color.accentColor : Color.secondary)
        }
    }
}

#endif
