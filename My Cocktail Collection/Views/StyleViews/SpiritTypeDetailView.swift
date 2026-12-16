//
//  SpiritTypeDetailView.swift
//  My Cocktail Collection
//
//  One spirit type, read-only: its family, and the bottles and cocktails that use it, with Edit
//  and Delete. Shown in the right-hand column on a full-width iPad. On iPhone, tapping a type
//  still opens the edit form directly.
//

import SwiftUI
import SwiftData

struct SpiritTypeDetailView: View {
    @Environment(\.modelContext) private var context
    let style: DB.SpiritStyle

    @State private var showEdit = false
    @State private var styleToDelete: DB.SpiritStyle?
    @State private var errorMessage: String?

    var body: some View {
        // After a delete the object is gone; show nothing while the column clears.
        if style.modelContext == nil || style.isDeleted {
            Color.clear
        } else {
            details
        }
    }

    /// Bottles of this type, A–Z.
    private var bottles: [DB.Bottle] {
        (style.bottles ?? [])
            .sorted { $0.brand.localizedCaseInsensitiveCompare($1.brand) == .orderedAscending }
    }

    /// My Library cocktails with this type as their base spirit, A–Z.
    private var cocktails: [DB.Cocktail] {
        (style.cocktails ?? [])
            .filter { $0.library == nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var details: some View {
        List {
            Section("Details") {
                LabeledContent {
                    Label(style.family.displayName, systemImage: style.family.symbolName)
                } label: {
                    Text("Family")
                }
                LabeledContent("Added By", value: style.isBuiltIn ? "Built In" : "You")
            }

            Section("Bottles") {
                if bottles.isEmpty {
                    Text("No bottles of this type in My Bar.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(bottles) { bottle in
                        BottleRow(bottle: bottle)
                    }
                }
            }

            Section("Cocktails") {
                if cocktails.isEmpty {
                    Text("No cocktails use this as their base spirit.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(cocktails) { cocktail in
                        CocktailRow(cocktail: cocktail)
                    }
                }
            }
        }
        .navigationTitle(style.name)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // "SwiftUI." is needed because the app's Core Data entity is also named Menu.
                SwiftUI.Menu {
                    Button(role: .destructive) {
                        styleToDelete = style
                    } label: {
                        Label("Delete Type", systemImage: "trash")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                Button("Edit") {
                    showEdit = true
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            AddEditStyleView(style: style)
        }
        .confirmDelete($styleToDelete, title: "Delete Type?") { style in
            "\(style.name) will be removed. Bottles and cocktails that use it keep everything else and just lose this type."
        } onDelete: { style in
            do {
                try StyleStore(context: context).delete(style)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .alert("Something Went Wrong", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
    }
}

#Preview {
    let container = try! CocktailModelContainer.make(inMemory: true)
    let context = container.mainContext
    try? ModelSeeder.seedBuiltIns(context: context, defaults: nil)
    let bourbon = try! StyleStore(context: context).style(named: "Bourbon")
    _ = try? BottleStore(context: context).addBottle(brand: "Buffalo Trace", style: bourbon, stock: .half, bottleCount: 2)
    return NavigationStack {
        SpiritTypeDetailView(style: bourbon!)
    }
    .modelContainer(container)
}
