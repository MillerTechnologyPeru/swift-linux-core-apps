//
//  FontPreview.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import FontBookCore
#if Apple
import CoreText
#endif

/// Fonts to draw faces with, found by their files rather than their names:
/// a face that isn't installed can be shown, and names are no guarantee of
/// which face they find.
enum FontPreview {

    /// A face to draw text with. The system's font is drawn instead where
    /// the file can't be read, as when it has just been removed.
    static func font(for face: FontFace, size: CGFloat) -> Font {
        #if Native
        return Font.custom(file: face.file, index: face.id.index, size: size)
        #else
        guard let descriptor = descriptor(for: face) else { return .system(size: size) }
        return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
        #endif
    }

    #if Apple
    /// The descriptors of the files drawn from, as reading one takes a while.
    private static var descriptors: [URL: [CTFontDescriptor]] = [:]

    private static func descriptor(for face: FontFace) -> CTFontDescriptor? {
        let found: [CTFontDescriptor]
        if let known = descriptors[face.file] {
            found = known
        } else {
            found = CTFontManagerCreateFontDescriptorsFromURL(face.file as CFURL) as? [CTFontDescriptor] ?? []
            if !found.isEmpty { descriptors[face.file] = found }
        }
        return found.indices.contains(face.id.index) ? found[face.id.index] : nil
    }
    #endif

    /// Whether text is drawn as it should be: Cacao doesn't shape text yet.
    static func drawsCorrectly(_ text: String) -> Bool {
        #if Native
        return !SampleText.needsShaping(text)
        #else
        return true
        #endif
    }
}

#endif
