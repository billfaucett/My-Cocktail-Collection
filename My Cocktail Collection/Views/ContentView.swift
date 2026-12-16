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
    /// A filtered cocktail list from the iPad sidebar: Favorites, a template or a base spirit family.
    case cocktailShortcut(CocktailShortcut)
}

/// The main screen: a tab for each part of the app.
///
/// Uses the iOS 18 tab view with the sidebar-adaptable style. On iPhone, and on iPad in a narrow
/// Split View or Slide Over window, it is the same bottom tab bar as before. On a full-width iPad it
/// shows a tab bar at the top that the user can turn into a sidebar.
///
/// The sidebar also has shortcuts to the cocktail list already filtered: Favorites, each template,
/// and each base spirit family in use. They are only added when the window is regular width (a
/// full-width iPad), so the iPhone and narrow iPad windows keep exactly four tabs. On a compact
/// tab bar, extra tabs would otherwise appear behind a "More" tab.
struct ContentView: View {
    @Environment(\.managedObjectContext) var context
    var isPreview = false
    @State private var startupError: String?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selection: AppSection = .cocktails
    /// Which tabs show in the iPad's top tab bar. The tab view only honours `defaultVisibility`
    /// when it has a customization, so this is what keeps the shortcuts out of the top bar.
    @AppStorage("tabViewCustomization") private var tabCustomization = TabViewCustomization()
    @Query private var allCocktails: [DB.Cocktail]

    var body: some View {
        TabView(selection: $selection) {
            Tab("Cocktails", systemImage: "wineglass", value: AppSection.cocktails) {
                CocktailListView()
            }
            .customizationID("cocktails")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)
            Tab("My Bar", systemImage: "cabinet", value: AppSection.myBar) {
                InventoryListView()
            }
            .customizationID("myBar")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)
            Tab("Menus", systemImage: "menucard", value: AppSection.menus) {
                MenusListView()
            }
            .customizationID("menus")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)
            Tab("Spirits", systemImage: "square.stack.3d.up", value: AppSection.spirits) {
                StyleListView()
            }
            .customizationID("spirits")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)

            if horizontalSizeClass == .regular {
                TabSection("Cocktail Shortcuts") {
                    shortcutTab(.favorites)
                }
                .defaultVisibility(.hidden, for: .tabBar)
                .customizationID("shortcuts")

                TabSection("Templates") {
                    ForEach(CocktailTemplate.allCases) { template in
                        shortcutTab(.template(template))
                    }
                }
                .defaultVisibility(.hidden, for: .tabBar)
                .customizationID("templates")

                TabSection("Base Spirits") {
                    ForEach(baseFamiliesInUse) { family in
                        shortcutTab(.family(family))
                    }
                }
                .defaultVisibility(.hidden, for: .tabBar)
                .customizationID("baseSpirits")
            }
        }
        .onChange(of: horizontalSizeClass) { _, sizeClass in
            // The shortcuts go away in a narrow window. If one was open, fall back to Cocktails.
            if sizeClass != .regular, case .cocktailShortcut = selection {
                selection = .cocktails
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($tabCustomization)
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

    /// A sidebar item that opens the cocktail list with a shortcut's filter.
    private func shortcutTab(_ shortcut: CocktailShortcut) -> some TabContent<AppSection> {
        Tab(shortcut.title, systemImage: shortcut.systemImage, value: AppSection.cocktailShortcut(shortcut)) {
            CocktailListView(shortcut: shortcut)
        }
        .customizationID(shortcut.customizationID)
    }

    /// Spirit families that at least one of my cocktails uses as its base, in display order.
    private var baseFamiliesInUse: [SpiritFamily] {
        let used = Set(allCocktails.filter { $0.library == nil }.compactMap { $0.baseStyle?.family })
        return SpiritFamily.allCases.filter { used.contains($0) }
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
