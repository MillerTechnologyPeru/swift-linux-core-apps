//
//  FontBookApp.swift
//  CoreApps
//

// The font book reads every font on the system and writes to the user's
// font folder, which a guest can't: it is a program only, on Cacao or on
// Apple's SwiftUI.
#if Native || Apple

import AppUI
import CoreAppsUI
import FontBookCore
import Foundation
#if Apple
import UniformTypeIdentifiers
#endif

/// The fonts installed, and font files to look at and install.
public struct FontBookApp: App {

    public init() {
        UTType.declareFonts()
    }

    /// The font files named on the command line: how the file manager opens
    /// one here.
    private static var arguments: [URL] {
        CommandLine.arguments.dropFirst()
            .filter { !$0.hasPrefix("-") }
            .map { URL(fileURLWithPath: $0).standardizedFileURL }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    public var body: some Scene {
        #if Native || os(macOS)
        // On a desktop the window opens at a phone's size.
        WindowGroup("Font Book") {
            FontBookView(opening: Self.arguments)
        }
        .defaultSize(width: Metrics.phoneSize.width, height: Metrics.phoneSize.height)
        #else
        WindowGroup {
            FontBookView(opening: Self.arguments)
        }
        #endif
    }
}

/// The families in a sidebar, and the one picked beside it; one over the
/// other at a phone's width.
struct FontBookView: View {

    @State private var model = FontBookModel()

    @State private var isOpening = false

    /// The family picked in the list. At a phone's width its view shows
    /// while there is one, and the list while there isn't.
    @State private var selected: String?

    let opening: [URL]

    var body: some View {
        @Bindable var model = model
        return NavigationSplitView {
            VStack(spacing: 0) {
                Picker("Show", selection: $model.scope) {
                    ForEach(FontScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, Metrics.screenPadding)
                .padding(.top, 8)
                filterBar
                list
            }
            .navigationTitle("Font Book")
            .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 400)
            .searchable(text: $model.query, prompt: Text("Search"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isOpening = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Open Fonts")
                    .disabled(!model.isAvailable)
                }
            }
        } detail: {
            if let selected {
                InstalledFamilyView(name: selected, model: model) { self.selected = nil }
                    .id(selected)
            } else {
                EmptyState("No Font Selected", message: "Choose a font to see it.")
            }
        }
        .fileImporter(isPresented: $isOpening, allowedContentTypes: UTType.fonts, allowsMultipleSelection: true) { result in
            switch result {
            case let .success(files): Task { await self.model.open(files) }
            case let .failure(error): model.problem = error.localizedDescription
            }
        }
        .sheet(item: $model.opened) { opened in
            OpenedFontsView(opened: opened, model: model)
        }
        .alert("Font Book", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
        .task {
            await self.model.start(opening: opening)
        }
    }

    private var problemIsShown: Binding<Bool> {
        // Over the opened fonts, the sheet shows it itself.
        Binding(
            get: { model.problem != nil && model.opened == nil },
            set: { if !$0 { model.problem = nil } }
        )
    }

    /// What the list is narrowed by.
    private var filterBar: some View {
        @Bindable var model = model
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Picker("Category", selection: $model.filter.category) {
                    Text("Any Category").tag(FontCategory?.none)
                    ForEach(FontCategory.allCases, id: \.self) { category in
                        Text(category.title).tag(FontCategory?.some(category))
                    }
                }
                .accessibilityIdentifier("category")
                Picker("Width", selection: $model.filter.isFixedWidth) {
                    Text("Any Width").tag(false)
                    Text("Fixed Width").tag(true)
                }
                .accessibilityIdentifier("width")
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .font(.footnote)
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.vertical, 8)
        }
        // As tall as the menus, leaving the list the rest.
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The families, always there for its selection, with what's said when
    /// there are none over it.
    private var list: some View {
        List(selection: $selected) {
            ForEach(model.families) { family in
                FamilyRow(family: family)
                    .tag(family.name)
                    .accessibilityIdentifier("family-\(family.name)")
            }
        }
        .overlay {
            if model.isLoading {
                ProgressView()
            } else if !model.isAvailable {
                EmptyState("No Fonts", message: "The fonts of this device can't be listed.")
            } else if !model.families.isEmpty {
                EmptyView()
            } else if !model.query.isEmpty {
                EmptyState("No Results", message: model.filter.isEmpty
                    ? "No font matches “\(model.query)”."
                    : "No font of that kind matches “\(model.query)”.")
            } else if !model.filter.isEmpty {
                EmptyState("No Fonts", message: "No font here is of that kind.")
            } else if model.scope == .user {
                EmptyState("No Fonts of Yours", message: "Fonts you install are listed here. Open a font file to install it.")
            } else {
                EmptyState("No Fonts")
            }
        }
    }
}

private extension FontCategory {

    var title: String {
        switch self {
        case .sansSerif: "Sans Serif"
        case .serif: "Serif"
        case .script: "Script"
        case .display: "Display"
        case .symbol: "Symbols"
        }
    }
}

/// A family in the list: its name and how many faces it has, with a letter
/// or two of it.
private struct FamilyRow: View {

    let family: FontFamily

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                // In the system's font, as a font of symbols can't write
                // its own name.
                Text(family.name)
                    .lineLimit(1)
                Text(family.faces.count == 1 ? "1 style" : "\(family.faces.count) styles")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
            if let face = family.regularFace, let initials = SampleText.initials(languages: face.languages) {
                Text(initials)
                    .font(FontPreview.font(for: face, size: 22))
                    .lineLimit(1)
                    .frame(maxWidth: 56, maxHeight: 32)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: Metrics.minimumTarget)
    }
}

/// A family that's installed, and removing it where it's the user's.
struct InstalledFamilyView: View {

    let name: String

    let model: FontBookModel

    /// Called once the family is gone.
    let onRemoved: () -> Void

    @State private var isConfirmingRemoval = false

    var body: some View {
        if let family = model.family(named: name) {
            let files = model.removableFiles(of: family)
            FamilyView(families: [family])
                .navigationTitle(family.name)
                .toolbar {
                    if !files.isEmpty {
                        ToolbarItem(placement: .primaryAction) {
                            Button("Remove", role: .destructive) { isConfirmingRemoval = true }
                                .disabled(model.isWorking)
                        }
                    }
                }
                .confirmationDialog("Remove “\(family.name)”?", isPresented: $isConfirmingRemoval) {
                    Button("Move to Trash", role: .destructive) {
                        Task {
                            await model.remove(files)
                            if model.family(named: name) == nil { onRemoved() }
                        }
                    }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text(Self.message(removing: files, of: family))
                }
        } else {
            EmptyState("No Font", message: "“\(name)” is no longer installed.")
                .navigationTitle(name)
        }
    }

    private static func message(removing files: [URL], of family: FontFamily) -> String {
        let removal = files.count == 1
            ? "“\(files[0].lastPathComponent)” goes to the trash, with every font in it."
            : "\(files.count) font files go to the trash, with every font in them."
        // Some of the family may be the system's.
        let isPartial = family.faces.contains { $0.location != .user }
        return isPartial ? removal + " The system's own “\(family.name)” stays." : removal
    }
}

/// Font files that were opened: what's in them, and a button to install
/// them.
struct OpenedFontsView: View {

    let opened: OpenedFonts

    let model: FontBookModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Metrics.screenPadding)
                        .padding(.top, 8)
                }
                FamilyView(families: opened.families)
            }
            .navigationTitle(opened.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(opened.isInstalled ? "Done" : "Cancel") { dismiss() }
                }
                if !opened.isInstalled {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Install") {
                            Task { await model.install(opened.files) }
                        }
                        .disabled(model.isWorking)
                    }
                }
            }
        }
        #if Apple && os(macOS)
        // A sheet there is as small as its content allows.
        .frame(minWidth: 340, minHeight: 520)
        #endif
        .alert("Font Book", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }

    private var note: String? {
        if opened.isInstalled { return "Installed in your fonts." }
        guard let first = opened.duplicates.first else { return nil }
        return opened.duplicates.count == 1
            ? "“\(first.fullName)” is already installed. Apps may use either one."
            : "\(opened.duplicates.count) of these fonts are already installed. Apps may use either copy."
    }
}

extension UTType {

    /// The kinds of font files that can be opened.
    static var fonts: [UTType] {
        [.trueTypeFont, .openTypeFont, .fontCollection]
    }

    private static var trueTypeFont: UTType { UTType(importedAs: "public.truetype-ttf-font") }

    private static var openTypeFont: UTType { UTType(importedAs: "public.opentype-font") }

    private static var fontCollection: UTType { UTType(importedAs: "public.truetype-collection-font") }

    /// Says which files are fonts, where the system doesn't know.
    static func declareFonts() {
        // Only Cacao's own UTType, on Linux, is told: on a Mac, Cacao's is
        // Apple's, which knows the extensions already.
        #if Native && !canImport(UniformTypeIdentifiers)
        declareFilenameExtension("ttf", for: .trueTypeFont)
        declareFilenameExtension("otf", for: .openTypeFont)
        declareFilenameExtension("ttc", for: .fontCollection)
        #endif
    }
}

#endif
