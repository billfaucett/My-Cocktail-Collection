//
//  BottleDetailView.swift
//  My Cocktail Collection
//
//  One bottle in My Bar, read-only, with Edit and Delete. Shown in the right-hand column on a
//  full-width iPad. On iPhone, tapping a bottle still opens the edit form directly.
//

import SwiftUI
import SwiftData

struct BottleDetailView: View {
    @Environment(\.modelContext) private var context
    let bottle: DB.Bottle

    @State private var showEdit = false
    @State private var bottleToDelete: DB.Bottle?
    @State private var errorMessage: String?

    var body: some View {
        // After a delete the object is gone; show nothing while the column clears.
        if bottle.modelContext == nil || bottle.isDeleted {
            Color.clear
        } else {
            details
        }
    }

    private var details: some View {
        List {
            Section {
                Thumbnail(data: bottle.photo, placeholder: .bottle, size: Theme.ImageSize.detail, cornerRadius: Theme.Radius.detail)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }

            Section("Details") {
                LabeledContent("Type", value: bottle.style?.name ?? "No Type")
                if let family = bottle.style?.family {
                    LabeledContent {
                        Label(family.displayName, systemImage: family.symbolName)
                    } label: {
                        Text("Family")
                    }
                }
                LabeledContent {
                    Badge(bottle.stock.description, color: bottle.stock.color)
                } label: {
                    Text("How Much Is Left")
                }
                LabeledContent("Bottles", value: "\(bottle.bottleCount)")
                LabeledContent("Added", value: bottle.dateAdded.formatted(date: .abbreviated, time: .omitted))
            }

            Section("Notes") {
                if bottle.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("No notes added yet.")
                        .foregroundStyle(.secondary)
                } else {
                    Text(bottle.notes)
                }
            }
        }
        .navigationTitle(bottle.brand)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // "SwiftUI." is needed because the app's Core Data entity is also named Menu.
                SwiftUI.Menu {
                    Button(role: .destructive) {
                        bottleToDelete = bottle
                    } label: {
                        Label("Delete Bottle", systemImage: "trash")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                Button {
                    run { try BottleStore(context: context).setFavorite(!bottle.isFavorite, for: bottle) }
                } label: {
                    Label(bottle.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                          systemImage: bottle.isFavorite ? "heart.fill" : "heart")
                }
                .tint(bottle.isFavorite ? Theme.favorite : nil)
                Button("Edit") {
                    showEdit = true
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            AddEditBottleView(bottle: bottle)
        }
        .confirmDelete($bottleToDelete, title: "Delete Bottle?") { bottle in
            "\(bottle.brand) will be removed from My Bar."
        } onDelete: { bottle in
            run { try BottleStore(context: context).delete(bottle) }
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

    private func run(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    let container = try! CocktailModelContainer.make(inMemory: true)
    let context = container.mainContext
    try? ModelSeeder.addMissingStyles(context: context, defaults: nil)
    let style = try? StyleStore(context: context).style(named: "Bourbon")
    let bottle = try! BottleStore(context: context).addBottle(brand: "Buffalo Trace", style: style, stock: .half, bottleCount: 2, isFavorite: true)
    return NavigationStack {
        BottleDetailView(bottle: bottle)
    }
    .modelContainer(container)
}
