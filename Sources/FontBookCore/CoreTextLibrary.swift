//
//  CoreTextLibrary.swift
//  CoreApps
//

#if os(macOS)

import CoreText
import FilesCore
import Foundation

/// The fonts Core Text knows of.
public struct CoreTextLibrary: FontLibrary {

    public let userFonts: UserFonts

    public init(userFonts: UserFonts = .home()) {
        self.userFonts = userFonts
    }

    public func faces() -> [FontFace] {
        let urls = CTFontManagerCopyAvailableFontURLs() as? [URL] ?? []
        // Each face has a URL, with its name as the fragment.
        let files = Set(urls.filter(\.isFileURL).map { URL(fileURLWithPath: $0.path) })
        return files.flatMap { file in
            faces(in: file, location: userFonts.contains(file) ? .user : .system)
        }
        // The system's own, such as ".SF NS", which it offers to no one.
        .filter { !$0.family.hasPrefix(".") }
        .describedByFiles()
    }

    public func faces(in file: URL) -> [FontFace] {
        faces(in: file, location: userFonts.contains(file) ? .user : .file).describedByFiles()
    }

    /// Nothing: Core Text follows the font folders itself.
    public func reload() {}

    public func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observer = Observer(
                DistributedNotificationCenter.default().addObserver(
                    forName: Notification.Name(kCTFontManagerRegisteredFontsChangedNotification as String),
                    object: nil,
                    queue: nil
                ) { _ in
                    continuation.yield()
                }
            )
            continuation.onTermination = { _ in
                DistributedNotificationCenter.default().removeObserver(observer.token)
            }
        }
    }

    /// The token of an observer, only ever given back.
    private struct Observer: @unchecked Sendable {

        let token: any NSObjectProtocol

        init(_ token: any NSObjectProtocol) {
            self.token = token
        }
    }

    private func faces(in file: URL, location: FontFace.Location) -> [FontFace] {
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] ?? []
        return descriptors.enumerated().compactMap { index, descriptor in
            guard let family = Self.value(descriptor, kCTFontFamilyNameAttribute) as? String else { return nil }
            let traits = Self.value(descriptor, kCTFontTraitsAttribute) as? [CFString: Any] ?? [:]
            let symbolic = CTFontSymbolicTraits(
                rawValue: (traits[kCTFontSymbolicTrait] as? NSNumber)?.uint32Value ?? 0
            )
            let width = (traits[kCTFontWidthTrait] as? NSNumber)?.doubleValue ?? 0
            return FontFace(
                id: FontFace.ID(file: file, index: index),
                family: family,
                style: Self.value(descriptor, kCTFontStyleNameAttribute) as? String ?? "Regular",
                fullName: Self.value(descriptor, kCTFontDisplayNameAttribute) as? String,
                postScriptName: Self.value(descriptor, kCTFontNameAttribute) as? String,
                weight: FontWeightScale.openType(
                    coreText: (traits[kCTFontWeightTrait] as? NSNumber)?.doubleValue ?? 0
                ),
                // From -1 to 1, where condensed is -0.2: 75%.
                width: Int((100 + width * 125).rounded()),
                slant: symbolic.contains(.traitItalic) ? .italic : .upright,
                format: Self.format(descriptor),
                isVariable: Self.value(descriptor, kCTFontVariationAxesAttribute) != nil,
                isFixedWidth: symbolic.contains(.traitMonoSpace),
                languages: Self.value(descriptor, kCTFontLanguagesAttribute) as? [String] ?? [],
                location: location
            )
        }
    }

    private static func value(_ descriptor: CTFontDescriptor, _ attribute: CFString) -> Any? {
        CTFontDescriptorCopyAttribute(descriptor, attribute)
    }

    /// The format, named as fontconfig names it.
    private static func format(_ descriptor: CTFontDescriptor) -> String? {
        guard let number = value(descriptor, kCTFontFormatAttribute) as? NSNumber else { return nil }
        switch CTFontFormat(rawValue: number.uint32Value) {
        case .openTypePostScript?: return "CFF"
        case .openTypeTrueType?, .trueType?: return "TrueType"
        case .postScript?: return "Type 1"
        case .bitmap?: return "Bitmap"
        default: return nil
        }
    }
}

#endif
