//
//  OpenWithView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI
import FilesCore
import Foundation

/// The apps that can open a file, to open it with one other than usual,
/// and to make that the usual one for files of its type.
struct OpenWithView: View {

    let file: URL

    let done: () -> Void

    @EnvironmentObject private var model: FilesModel

    /// Read when the sheet opens: it looks through every installed app.
    @State private var apps: [Application] = []

    @State private var isRead = false

    @State private var isRemembered = false

    var body: some View {
        NavigationStack {
            Group {
                if apps.isEmpty {
                    EmptyState(isRead ? "No Apps" : "", message: isRead ? "No installed app says it opens files like this." : nil)
                } else {
                    List {
                        Section {
                            ForEach(apps) { app in
                                Button {
                                    open(with: app)
                                } label: {
                                    HStack(spacing: 12) {
                                        AppIcon(app: app, side: 24)
                                        Text(app.name)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        if app.id == apps[0].id {
                                            Text("Usual")
                                                .font(.caption)
                                                .foregroundStyle(Color.secondary)
                                        }
                                    }
                                    .frame(minHeight: Metrics.minimumTarget - 8)
                                }
                                .plainButton()
                            }
                        }
                        Section {
                            Toggle("Always Use It", isOn: $isRemembered)
                        } footer: {
                            Text("The app you choose opens every file of this type from then on.")
                        }
                    }
                }
            }
            .navigationTitle("Open With")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: done)
                }
            }
        }
        .task {
            let file = file
            apps = await Task.detached { DefaultApps.current().apps(for: FileTypes.installed.type(of: file)) }.value
            isRead = true
        }
    }

    private func open(with app: Application) {
        model.attempt {
            if isRemembered { try DefaultApps.choose(app, for: [FileTypes.installed.type(of: file)]) }
            try Applications.launch(app, opening: [file])
        }
        done()
    }
}

#endif
