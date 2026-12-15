//
//  Picture.swift
//  CoreApps
//

import Foundation

/// A picture read from a file, as far as it's read here: PNG is left to
/// whoever draws it, and JPEG is turned into pixels.
public enum Picture: Sendable {

    case png(Data)

    case jpeg(JPEGImage)

    /// The names of files that can be one.
    public static let extensions: Set<String> = ["png", "jpg", "jpeg"]

    /// Whether a file can be one, by its name.
    public static func canBe(_ file: URL) -> Bool {
        extensions.contains(file.pathExtension.lowercased())
    }

    /// Reads a file, or gives `nil` for one that isn't a picture.
    ///
    /// - Parameter isReduced: For showing it small, which is quick for a
    ///   JPEG.
    public init?(contentsOf file: URL, isReduced: Bool = false) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            self = .png(data)
        } else if JPEGImage.isJPEG(data), let image = JPEGImage(data, isReduced: isReduced) {
            self = .jpeg(image)
        } else {
            return nil
        }
    }

    /// The picture with neither side longer than a number of pixels, as far
    /// as it's pixels already.
    public func fitting(_ longest: Int) -> Picture {
        guard case let .jpeg(image) = self else { return self }
        return .jpeg(image.fitting(longest))
    }
}
