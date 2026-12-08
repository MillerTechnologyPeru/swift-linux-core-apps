//
//  Thumbnails.swift
//  CoreApps
//

import Foundation

/// Where a small picture of a file comes from: the file itself when it's
/// an image the app can draw, else the desktop's thumbnail cache, which
/// other programs fill (the freedesktop thumbnail specification).
public enum Thumbnails {

    /// The largest image file read to draw it small.
    public static let byteLimit: Int64 = 8_000_000

    /// A file's URI as the thumbnail cache hashes it: `file://` and the
    /// absolute path, with what a URI can't hold percent-encoded.
    public static func uri(for file: URL) -> String {
        var uri = "file://"
        let hex = Array("0123456789ABCDEF".utf8)
        var bytes = [UInt8]()
        for byte in file.standardizedFileURL.path.utf8 {
            if unescaped.contains(byte) {
                bytes.append(byte)
            } else {
                bytes.append(UInt8(ascii: "%"))
                bytes.append(hex[Int(byte >> 4)])
                bytes.append(hex[Int(byte & 0x0F)])
            }
        }
        uri += String(decoding: bytes, as: UTF8.self)
        return uri
    }

    /// The bytes GLib leaves as they are in a file's URI: letters, digits
    /// and these marks.
    private static let unescaped: Set<UInt8> = Set(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/!$&'()*+,;=:@".utf8
    )

    /// The name of a file's thumbnail in the cache: the MD5 of its URI.
    public static func cacheName(for file: URL) -> String {
        MD5.hexDigest(of: Array(uri(for: file).utf8)) + ".png"
    }

    /// The thumbnail cache: `thumbnails` in `$XDG_CACHE_HOME`, or in
    /// `.cache` at home.
    public static func cacheDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    ) -> URL {
        let cache: URL
        if let named = environment["XDG_CACHE_HOME"], named.hasPrefix("/") {
            cache = URL(fileURLWithPath: named, isDirectory: true)
        } else {
            cache = home.appendingPathComponent(".cache", isDirectory: true)
        }
        return cache.appendingPathComponent("thumbnails", isDirectory: true)
    }

    /// Where a file's thumbnails would be in the cache, the smallest that
    /// suits an icon first: 128 pixels, then 256 and larger.
    public static func cached(for file: URL, in directory: URL) -> [URL] {
        let name = cacheName(for: file)
        return ["normal", "large", "x-large", "xx-large"].map {
            directory.appendingPathComponent($0, isDirectory: true).appendingPathComponent(name)
        }
    }

    /// Whether an item is drawn from its own file: an image in a format
    /// the app decodes, and not too large to read for an icon.
    public static func drawsFile(_ item: FileItem, formats: Set<String>) -> Bool {
        guard item.kind == .image, let size = item.size, size > 0, size <= byteLimit else {
            return false
        }
        return formats.contains(item.url.pathExtension.lowercased())
    }

    /// Whether data starts as a PNG file does.
    public static func isPNG(_ data: Data) -> Bool {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }

    /// The data to draw an item small from, or `nil` when it has no
    /// picture: its own file when that's drawn, else its thumbnail in the
    /// cache, if one is there that's no older than the file. A cached
    /// thumbnail is a PNG.
    public static func data(for item: FileItem, formats: Set<String>, cacheDirectory: URL) -> Data? {
        guard !item.isFolder else {
            return nil
        }
        if drawsFile(item, formats: formats), let data = try? Data(contentsOf: item.url) {
            return data
        }
        for url in cached(for: item.url, in: cacheDirectory) {
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let made = values.contentModificationDate else {
                continue
            }
            if let modified = item.modified, made < modified {
                continue
            }
            if let data = try? Data(contentsOf: url), isPNG(data) {
                return data
            }
        }
        return nil
    }
}
