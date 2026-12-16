//
//  ScreenshotApp.swift
//  CoreApps
//

// Screenshot runs the desktop's screenshot tool, CacaoScreenshot, which no
// guest may: it is a program only, on Cacao.
#if Native

import AppUI
import CoreAppsUI
import FilesCore
import Foundation
import Observation
import ScreenshotCore

/// Takes screenshots, as the toolbar does, and shows the ones saved. It
/// closes as the screenshot is taken, as the Mac's does.
public struct ScreenshotApp: App {

    public init() { }

    public var body: some Scene {
        WindowGroup("Screenshot") {
            ScreenshotView()
        }
        .defaultSize(width: 420, height: 560)
    }
}

/// The screenshot to take, and the ones taken.
@Observable
final class ScreenshotModel {

    var request = ScreenshotRequest()

    private(set) var saved: [SavedScreenshot] = []

    var problem: String?

    let folder = SavedScreenshots.folder()

    func reload() {
        saved = SavedScreenshots.list(in: folder)
    }

    /// Sets the tool taking the screenshot, which goes on after the app
    /// has closed. Returns whether it started.
    func take() -> Bool {
        guard let tool = ScreenshotTool.locate() else {
            problem = "The screenshot tool isn't installed."
            return false
        }
        let process = Process()
        process.executableURL = tool
        process.arguments = request.takenAfterClosing.arguments
        do {
            try process.run()
            return true
        } catch {
            problem = "The screenshot tool couldn't be started."
            return false
        }
    }

    func open(_ screenshot: SavedScreenshot) {
        do {
            try FileOpener.open(screenshot.url)
        } catch {
            problem = error.localizedDescription
        }
    }

    func showFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try FileOpener.open(folder)
        } catch {
            problem = error.localizedDescription
        }
    }
}

struct ScreenshotView: View {

    @State private var model = ScreenshotModel()

    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        @Bindable var model = model
        return NavigationStack {
            VStack(spacing: 0) {
                Form {
                    Section {
                        Picker("Take", selection: $model.request.mode) {
                            ForEach(ScreenshotMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        Picker("Delay", selection: $model.request.delay) {
                            ForEach(ScreenshotRequest.delays, id: \.self) { delay in
                                Text(delay == 0 ? "None" : "\(delay) seconds").tag(delay)
                            }
                        }
                        Toggle("Show Pointer", isOn: $model.request.showsPointer)
                        Toggle("Copy to Clipboard", isOn: $model.request.copiesToClipboard)
                    } footer: {
                        Text(footer)
                    }
                    Section {
                        Button(model.request.mode == .screen ? "Take Screenshot" : "Choose \(model.request.mode.title)…") {
                            // The app closes, out of the picture.
                            if model.take() { dismissWindow() }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    Section("Screenshots") {
                        if model.saved.isEmpty {
                            Text("Screenshots you take are saved in Screenshots in your Pictures.")
                                .foregroundStyle(Color.secondary)
                        }
                        ForEach(model.saved) { screenshot in
                            Button {
                                model.open(screenshot)
                            } label: {
                                Label(screenshot.name, systemImage: "photo")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Screenshot")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Show in Files") { model.showFolder() }
                }
            }
        }
        .alert("Screenshot", isPresented: problemIsShown) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
        .onAppear { model.reload() }
    }

    private var footer: String {
        switch model.request.mode {
        case .screen: "Shift-Super-3 takes one too, and Shift-Super-5 shows the screenshot toolbar."
        case .window: "Click the window to take. Shift-Super-5 shows the screenshot toolbar."
        case .area: "Drag over what to take. Shift-Super-4 does this too."
        }
    }

    private var problemIsShown: Binding<Bool> {
        Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })
    }
}

#endif
