//
//  ChoiceList.swift
//  CoreApps
//

#if Native || Apple

import AppUI
import CoreAppsUI

/// Picks one of many, found by typing part of it: a time zone, a language.
struct ChoiceList<Item: Identifiable>: View {

    let title: String

    /// Those matching what's typed.
    let items: (String) -> [Item]

    let name: (Item) -> String

    let detail: (Item) -> String

    /// Called with the one picked, or `nil` if none was.
    let done: (Item?) -> Void

    /// More than these aren't shown: typing finds the rest.
    private let limit = 300

    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(items(query).prefix(limit)) { item in
                    Button {
                        done(item)
                    } label: {
                        HStack {
                            Text(name(item))
                                .foregroundStyle(Color.primary)
                            Spacer(minLength: 8)
                            Text(detail(item))
                                .font(.footnote)
                                .foregroundStyle(Color.secondary)
                        }
                        .lineLimit(1)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: Metrics.minimumTarget - 8)
                        .contentShape(Rectangle())
                    }
                    .plainButton()
                    .accessibilityIdentifier("choice-\(item.id)")
                }
            }
            .searchable(text: $query, prompt: Text("Search"))
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { done(nil) }
                }
            }
        }
    }
}

/// A setting whose value is picked in a sheet.
struct ChoiceRow: View {

    let title: String

    let value: String

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Text(value)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
            .frame(minHeight: Metrics.minimumTarget)
            .contentShape(Rectangle())
        }
        .plainButton()
    }
}

#endif
