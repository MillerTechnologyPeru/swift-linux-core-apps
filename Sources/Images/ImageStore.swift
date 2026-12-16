//
//  ImageStore.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import FilesCore
import Foundation
import ImagesCore
#if Apple && canImport(UIKit)
import UIKit
#elseif Apple && canImport(AppKit)
import AppKit
#endif

/// An image read from a file, ready to draw.
struct LoadedImage {

    let image: Image

    let size: PixelSize

    let format: ImageFormat?
}

/// Why a file isn't shown.
enum ImageFailure: Error, Equatable {
    /// The file couldn't be read.
    case unreadable(String)
    /// The file isn't an image of a kind known.
    case notAnImage
    /// The file is an image of a kind that can't be drawn here yet.
    case unsupported(ImageFormat)
    /// The file is an image of a kind known, but damaged or an odd one.
    case undecodable(ImageFormat)

    var message: String {
        switch self {
        case let .unreadable(reason): reason
        case .notAnImage: "This file isn't an image."
        case let .unsupported(format): "\(format.name) images can't be shown yet."
        case let .undecodable(format): "This \(format.name) image is damaged, or of a kind that can't be shown."
        }
    }
}

/// Reads images from files, without holding up the window, and keeps the last
/// ones, so that drawing one again (every frame of a pinch, every pass over a
/// grid) doesn't read it again.
@MainActor
final class ImageStore: ObservableObject {

    private struct Key: Hashable {
        var url: URL
        /// Whether it's to show small.
        var isThumbnail: Bool
    }

    /// What tells a file from the same one changed since.
    private struct Stamp: Equatable, Sendable {

        var modified: Date?

        var size: Int?

        init(_ url: URL) {
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path)
            modified = attributes?[.modificationDate] as? Date
            size = (attributes?[.size] as? NSNumber)?.intValue
        }
    }

    private typealias Entry = (result: Result<LoadedImage, ImageFailure>, stamp: Stamp)

    /// A few images whole, and as many small ones as show at once.
    private var images = RecentCache<Key, Entry>(limit: 250_000_000, minimumCount: 2)

    private var thumbnails = RecentCache<Key, Entry>(limit: 120_000_000, minimumCount: 60)

    /// The images to read, the one asked for last to be read first: it's
    /// the one being looked at.
    private var waiting: [Key] = []

    private var reading: Set<Key> = []

    /// Counts the images read, for the views to look again.
    @Published private var readings = 0

    /// How many are read at a time.
    private static let readers = 2

    /// The largest file read.
    private nonisolated static let byteLimit = 200_000_000

    /// The longest side drawn: some graphics cards take no more.
    private nonisolated static let longestSide = 4096

    /// An image, or `nil` while it's being read.
    func image(at url: URL) -> Result<LoadedImage, ImageFailure>? {
        find(Key(url: url, isThumbnail: false), in: &images)
    }

    /// An image to show small, or `nil` while it's being read.
    func thumbnail(at url: URL) -> Result<LoadedImage, ImageFailure>? {
        find(Key(url: url, isThumbnail: true), in: &thumbnails)
    }

    private func find(_ key: Key, in cache: inout RecentCache<Key, Entry>) -> Result<LoadedImage, ImageFailure>? {
        let found = cache.value(for: key)
        // One changed since shows as it was until it's read again.
        if found == nil || found?.stamp != Stamp(key.url) { request(key) }
        return found?.result
    }

    /// Forgets a file that went away.
    func forget(_ url: URL) {
        images.remove(Key(url: url, isThumbnail: false))
        thumbnails.remove(Key(url: url, isThumbnail: true))
    }

    // MARK: Reading

    private func request(_ key: Key) {
        guard !reading.contains(key), waiting.last != key else { return }
        waiting.removeAll { $0 == key }
        waiting.append(key)
        // Those scrolled past long ago are asked for again if they're back.
        if waiting.count > 200 { waiting.removeFirst() }
        readNext()
    }

    private func readNext() {
        guard reading.count < Self.readers, let key = waiting.popLast() else { return }
        reading.insert(key)
        Task {
            let stamp = Stamp(key.url)
            let contents = await Task.detached(priority: .userInitiated) { Self.read(key.url, isThumbnail: key.isThumbnail) }.value
            let (result, cost) = Self.image(of: contents)
            if key.isThumbnail {
                thumbnails.insert((result, stamp), for: key, cost: cost)
            } else {
                images.insert((result, stamp), for: key, cost: cost)
            }
            reading.remove(key)
            readings += 1
            readNext()
        }
    }

    /// What a file has, as far as it's read away from the window.
    private enum Contents: Sendable {
        case failure(ImageFailure)
        /// A file's bytes, for the system to decode.
        case data(Data, PixelSize?, ImageFormat)
        #if Native
        /// Pixels, and the size of the image they're of.
        case pixels(JPEGImage, PixelSize)
        #endif
    }

    private nonisolated static func read(_ url: URL, isThumbnail: Bool) -> Contents {
        let data: Data
        do {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= byteLimit else { return .failure(.unreadable("This file is too large to show.")) }
            data = try Data(contentsOf: url)
        } catch {
            return .failure(.unreadable(error.localizedDescription))
        }
        let header = [UInt8](data.prefix(1 << 18))
        guard let format = ImageFormat(header: header) else { return .failure(.notAnImage) }
        let size = PixelSize(header: header)
        #if Native
        switch format {
        case .png:
            guard size != nil else { return .failure(.undecodable(format)) }
            return .data(data, size, format)
        case .jpeg:
            // An eighth of its size is quick to read, and enough when it's
            // still as large as a thumbnail.
            let isReduced = isThumbnail && size.map { min($0.width, $0.height) >= 1600 } ?? false
            guard let image = JPEGImage(data, isReduced: isReduced) else { return .failure(.undecodable(format)) }
            let whole = isReduced ? size! : PixelSize(width: image.width, height: image.height)
            return .pixels(image.fitting(isThumbnail ? 400 : longestSide), whole)
        default:
            // The other formats wait for decoders.
            return .failure(.unsupported(format))
        }
        #else
        return .data(data, size, format)
        #endif
    }

    /// The image of what was read, and the memory it takes.
    private static func image(of contents: Contents) -> (Result<LoadedImage, ImageFailure>, cost: Int) {
        switch contents {
        case let .failure(reason):
            return (.failure(reason), 0)
        #if Native
        case let .pixels(pixels, size):
            let image = Image(pixels: pixels.pixels, width: pixels.width, height: pixels.height, bytesPerRow: pixels.width * 4)
            return (.success(LoadedImage(image: image, size: size, format: .jpeg)), pixels.pixels.count)
        #endif
        case let .data(data, headerSize, format):
            #if Native
            let size = headerSize ?? PixelSize(width: 1, height: 1)
            return (.success(LoadedImage(image: Image(pngData: data), size: size, format: format)), data.count)
            #elseif canImport(UIKit)
            guard let decoded = UIImage(data: data) else { return (.failure(.undecodable(format)), 0) }
            let size = headerSize ?? PixelSize(
                width: Int(decoded.size.width * decoded.scale),
                height: Int(decoded.size.height * decoded.scale)
            )
            return (.success(LoadedImage(image: Image(uiImage: decoded), size: size, format: format)), data.count)
            #elseif canImport(AppKit)
            guard let decoded = NSImage(data: data) else { return (.failure(.undecodable(format)), 0) }
            let size = headerSize ?? PixelSize(width: Int(decoded.size.width), height: Int(decoded.size.height))
            return (.success(LoadedImage(image: Image(nsImage: decoded), size: size, format: format)), data.count)
            #else
            return (.failure(.unsupported(format)), 0)
            #endif
        }
    }

    /// The images directly in a folder, by name, and the folders in it.
    static func contents(of folder: URL) -> (folders: [FileItem], images: [FileItem]) {
        let items = (try? DirectoryListing.load(folder)) ?? []
        return (items.filter(\.isFolder), items.filter { $0.kind == .image })
    }
}

#endif
