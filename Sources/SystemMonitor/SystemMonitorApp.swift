//
//  SystemMonitorApp.swift
//  CoreApps
//

// The system monitor reads the kernel's files and ends other programs, which
// a guest can't: it is a program only, on Cacao or on Apple's SwiftUI.
#if Native || Apple

import AppUI
import CoreAppsUI
import SystemMonitorCore

/// How busy the computer is, and what keeps it so.
public struct SystemMonitorApp: App {

    public init() { }

    public var body: some Scene {
        #if Native || os(macOS)
        // On a desktop the window opens at a phone's size.
        WindowGroup("System Monitor") {
            SystemMonitorView()
        }
        .defaultSize(width: Metrics.phoneSize.width, height: Metrics.phoneSize.height)
        #else
        WindowGroup {
            SystemMonitorView()
        }
        #endif
    }
}

/// The resources or the processes, one picked over them.
struct SystemMonitorView: View {

    private enum Page: String, CaseIterable, Identifiable {
        case resources = "Resources"
        case processes = "Processes"

        var id: String { rawValue }
    }

    @State private var model = SystemMonitorModel()

    @State private var page = Page.resources

    @State private var searchText = ""

    @State private var sort = ProcessSort.processor

    @State private var showsAll = false

    var body: some View {
        NavigationStack {
            Group {
                if model.isSupported {
                    VStack(spacing: 0) {
                        Picker("Show", selection: $page) {
                            ForEach(Page.allCases) { page in
                                Text(page.rawValue).tag(page)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.horizontal, Metrics.screenPadding)
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("page")
                        switch page {
                        case .resources:
                            ResourcesView(model: model)
                        case .processes:
                            processes
                        }
                    }
                } else {
                    EmptyState("Needs Linux", message: "System Monitor reads its figures from Linux's kernel, which this system doesn't have.")
                }
            }
            .navigationTitle("System Monitor")
            #if Apple && os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .task { await model.follow() }
    }

    private var processes: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Search", text: $searchText)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("search")
                Menu(sort.title) {
                    Picker("Sort by", selection: $sort) {
                        ForEach(ProcessSort.allCases) { sort in
                            Text(sort.title).tag(sort)
                        }
                    }
                }
                Menu(showsAll ? "Everyone's" : "Mine") {
                    Picker("Whose", selection: $showsAll) {
                        Text("Mine").tag(false)
                        Text("Everyone's").tag(true)
                    }
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.bottom, 8)
            ProcessesView(model: model, searchText: $searchText, sort: $sort, showsAll: $showsAll)
        }
    }
}

#endif
