//
//  FamilyView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FontBookCore
import Foundation

/// The faces of one family, or of each of the families in some files: as a
/// sample, by their characters, and what they say of themselves.
struct FamilyView: View {

    private enum Page: String, CaseIterable, Identifiable {
        case sample = "Sample"
        case characters = "Characters"
        case info = "Info"

        var id: String { rawValue }
    }

    let families: [FontFamily]

    @State private var page = Page.sample

    /// The face the characters and the info are of. The regular one, until
    /// another is picked.
    @State private var pickedID: FontFace.ID?

    /// What the face's file says, once it's read.
    @State private var details: FontDetails?

    private var faces: [FontFace] { families.flatMap(\.faces) }

    private var face: FontFace? {
        faces.first { $0.id == pickedID } ?? families.first?.regularFace
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $page) {
                ForEach(Page.allCases) { page in
                    Text(page.rawValue).tag(page)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.vertical, 8)
            if page != .sample, faces.count > 1, let face {
                Picker("Style", selection: Binding(get: { face.id }, set: { pickedID = $0 })) {
                    ForEach(faces) { face in
                        Text(title(of: face)).tag(face.id)
                    }
                }
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.bottom, 8)
            }
            content
        }
        .task(id: face?.id) {
            await readDetails()
        }
    }

    private func readDetails() async {
        details = nil
        guard let face else { return }
        let read = await Task.detached(priority: .userInitiated) { FontDetails(of: face) }.value
        if !Task.isCancelled { details = read }
    }

    @ViewBuilder
    private var content: some View {
        if let face, let details {
            switch page {
            case .sample:
                SampleView(faces: faces, text: details.sampleText, title: title)
            case .characters:
                CharactersView(face: face, characters: details.characters)
                    .id(face.id)
            case .info:
                InfoView(face: face, details: details)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// A face's name among the others: its style, its family where there
    /// are several, and its file where that has the same of both as another,
    /// as when a font is installed in two formats.
    private func title(of face: FontFace) -> String {
        let name = families.count == 1 ? face.style : "\(face.family) \(face.style)"
        let isShared = faces.contains { $0.id != face.id && $0.family == face.family && $0.style == face.style }
        return isShared ? "\(name) (\(face.file.lastPathComponent))" : name
    }
}

// MARK: - Sample

/// Each face on lines of its own, with text and at a size of one's choice.
private struct SampleView: View {

    let faces: [FontFace]

    let title: (FontFace) -> String

    @State private var text: String

    @State private var size: Double = 28

    init(faces: [FontFace], text: String, title: @escaping (FontFace) -> String) {
        self.faces = faces
        self.title = title
        _text = State(initialValue: text)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                TextField("Sample", text: $text)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 10) {
                    Slider(value: $size, in: 10 ... 96, step: 1)
                        .accessibilityLabel("Size")
                    Text("\(Int(size)) pt")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
                if !FontPreview.drawsCorrectly(text) {
                    Text("This script isn't drawn correctly yet: its letters don't join or combine as they should.")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(faces) { face in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title(face))
                                .font(.caption)
                                .foregroundStyle(Color.secondary)
                            Text(text)
                                .font(FontPreview.font(for: face, size: size))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(Metrics.screenPadding)
            }
        }
    }
}

// MARK: - Characters

/// The characters of a face, and the name of the one that's picked.
private struct CharactersView: View {

    /// How many are shown at first, and added at a time: a Chinese font has
    /// tens of thousands.
    private static let batch = 600

    let face: FontFace

    let characters: FontCharacters

    @State private var shown = Self.batch

    @State private var picked: Unicode.Scalar?

    var body: some View {
        if characters.scalars.isEmpty {
            EmptyState("No Characters", message: "The characters of this kind of font can't be listed.")
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
                        ForEach(characters.scalars.prefix(shown), id: \.value) { scalar in
                            Button {
                                picked = scalar
                            } label: {
                                Text(String(Character(scalar)))
                                    .font(FontPreview.font(for: face, size: 24))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(Color.accentColor.opacity(picked == scalar ? 0.25 : 0))
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Self.name(of: scalar))
                        }
                    }
                    .padding(Metrics.screenPadding)
                    if shown < characters.scalars.count {
                        Button("Show More") { shown += Self.batch }
                            .padding(.bottom, Metrics.screenPadding)
                    }
                }
                Divider()
                footer
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 12) {
            if let picked {
                Text(String(Character(picked)))
                    .font(FontPreview.font(for: face, size: 36))
                    .lineLimit(1)
                    .frame(width: 56, height: 52)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.name(of: picked))
                        .font(.subheadline)
                        .lineLimit(2)
                    Text(FontCharacters.code(of: picked))
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            } else {
                Text(characters.scalars.count == 1 ? "1 character" : "\(characters.scalars.count) characters")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Metrics.screenPadding)
        .frame(minHeight: 60)
    }

    /// A character's name in Unicode, "Latin Small Letter A", or its code
    /// where it has none.
    private static func name(of scalar: Unicode.Scalar) -> String {
        (scalar.properties.name ?? scalar.properties.nameAlias)?.capitalized ?? FontCharacters.code(of: scalar)
    }
}

// MARK: - Info

/// What a face's file says of it.
private struct InfoView: View {

    let face: FontFace

    let details: FontDetails

    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                field("Full Name", face.fullName)
                field("PostScript Name", face.postScriptName)
                field("Family", face.family)
                field("Style", face.style)
                field("Version", details.version)
                field("Kind", kind)
            }
            if !details.axes.isEmpty {
                Section("Varies By") {
                    ForEach(details.axes, id: \.tag) { axis in
                        field(axis.name, "\(Self.number(axis.range.lowerBound)) to \(Self.number(axis.range.upperBound))")
                    }
                }
            }
            Section {
                field("Characters", details.characters.scalars.isEmpty ? nil : "\(details.characters.scalars.count)")
                field("Languages", languages)
            }
            Section {
                field("Designer", details.designer)
                link(details.designerURL)
                field("Manufacturer", details.manufacturer)
                field("Description", details.description)
                field("Copyright", details.copyright)
                field("Trademark", details.trademark)
            }
            Section {
                field("License", details.license)
                link(details.licenseURL)
                field("Embedding", embedding)
            }
            Section {
                field("File", face.file.path)
            }
        }
    }

    /// A field: what it is, small, above its value. Nothing where the font
    /// doesn't say.
    @ViewBuilder
    private func field(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                Text(value)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func link(_ url: URL?) -> some View {
        if let url {
            Button {
                openURL(url)
            } label: {
                Text(url.absoluteString)
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var kind: String? {
        guard let format = face.format else { return face.isVariable ? "Variable" : nil }
        let name = format == "CFF" ? "OpenType" : format
        return face.isVariable ? "\(name), variable" : name
    }

    private var embedding: String? {
        switch details.embedding {
        case .installable?: "Allowed"
        case .editable?: "Allowed in documents that can be edited"
        case .previewAndPrint?: "Allowed for reading and printing only"
        case .restricted?: "Not allowed without permission"
        case nil: nil
        }
    }

    /// The languages by name, for the user to read.
    private var languages: String? {
        let names = Set(face.languages.compactMap { Locale.current.localizedString(forIdentifier: $0) })
        return names.isEmpty ? nil : names.sorted().joined(separator: ", ")
    }

    private static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}

#endif
