//
//  ContentView.swift
//  My Cocktail Collection
//
//  Created by William Faucett on 2/24/24.
//

import SwiftUI
import CoreData
import SwiftData

/// The app's main sections, one per tab (iPhone) or sidebar item (iPad).
enum AppSection: Hashable {
    case cocktails
    case myBar
    case menus
    case spirits
}

/// The main screen: a tab for each part of the app.
///
/// Uses the iOS 18 tab view with the sidebar-adaptable style. On iPhone, and on iPad in a narrow
/// Split View or Slide Over window, it is the same bottom tab bar as before. On a full-width iPad it
/// shows a tab bar at the top that the user can turn into a sidebar.
struct ContentView: View {
    @Environment(\.managedObjectContext) var context
    var isPreview = false
    @State private var startupError: String?
    @State private var selection: AppSection = .cocktails

    var body: some View {
        TabView(selection: $selection) {
            Tab("Cocktails", systemImage: "wineglass", value: AppSection.cocktails) {
                CocktailListView()
            }
            Tab("My Bar", systemImage: "cabinet", value: AppSection.myBar) {
                InventoryListView()
            }
            Tab("Menus", systemImage: "menucard", value: AppSection.menus) {
                MenusListView()
            }
            Tab("Spirits", systemImage: "square.stack.3d.up", value: AppSection.spirits) {
                StyleListView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onAppear {
            if !isPreview {
                DataController.seedIfNeeded(context: context)
                startupError = AppStartup.lastErrorMessage
            }
        }
        .alert("Couldn't Move Your Recipes", isPresented: Binding(
            get: { startupError != nil },
            set: { if !$0 { startupError = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("\(startupError ?? "") Your recipes are safe in the old database, and the app will try again next time it opens.")
        }
    }
}

#Preview {
    let context = DataController(inMemory: true).container.viewContext
    DataController.seedIfNeeded(context: context)
    let container = try! CocktailModelContainer.make(inMemory: true)
    try? ModelSeeder.seedBuiltIns(context: container.mainContext, defaults: nil)
    return ContentView(isPreview: true)
        .environment(\.managedObjectContext, context)
        .modelContainer(container)
}
