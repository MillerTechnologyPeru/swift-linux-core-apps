//
//  SearchView.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CalendarCore
import CoreAppsUI
import Foundation

/// Finds events by what they're called, where they are and their notes: the
/// ones to come first, and then those that are over.
struct SearchView: View {

    @EnvironmentObject private var store: CalendarStore

    /// Called with the occurrence picked, or `nil` if none was.
    let done: (Occurrence?) -> Void

    @State private var text = ""

    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // A field of its own, as a sheet's bar hasn't room for one.
                TextField("Title, place or notes", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .focused($isTyping)
                    .onAppear { isTyping = true }
                    .padding(.horizontal, Metrics.screenPadding)
                    .padding(.vertical, 10)
                    .accessibilityIdentifier("find-events")
                results
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("Find Events")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { done(nil) }
                }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let found = Agenda.search(store.shownEvents, for: text, now: store.now)
        if found.isEmpty {
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                Spacer()
            } else {
                EmptyState("No Events Found")
            }
        } else {
            List(found) { occurrence in
                Button {
                    done(occurrence)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CalendarText.relativeDate(occurrence.start.date, today: store.today))
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                        OccurrenceRow(occurrence: occurrence, day: occurrence.start.date)
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
    }
}

#endif
