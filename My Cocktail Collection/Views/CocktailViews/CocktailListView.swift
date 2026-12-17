//
//  CocktailListView.swift
//  My Cocktail Collection
//
//  Created by William Faucett on 2/24/24.
//

import SwiftUI
import SwiftData

/// Which cocktails the base spirit filter shows.
enum CocktailFilter: Hashable {
    case all
    case family(SpiritFamily)
    case style(DB.SpiritStyle)
}

/// A ready-made filter on the cocktail list, shown as a sidebar shortcut on iPad.
enum CocktailShortcut: Hashable {
    case favorites
    case template(CocktailTemplate)
    case family(SpiritFamily)

    var title: String {
        switch self {
        case .favorites: return "Favorites"
        case .template(let template): return template.displayName
        case .family(let family): return family.displayName
        }
    }

    /// A stable ID for the iPad tab view's customization.
    var customizationID: String {
        switch self {
        case .favorites: return "shortcut.favorites"
        case .template(let template): return "shortcut.template.\(template.rawValue)"
        case .family(let family): return "shortcut.family.\(family.rawValue)"
        }
    }

    var systemImage: String {
        switch self {
        case .favorites: return "heart"
        case .template(let template): return template.symbolName
        case .family(let family): return family.symbolName
        }
    }
}

extension CocktailShortcut {
    /// Spirit families that at least one of my cocktails uses as its base, in display order.
    /// These are the sidebar's Base Spirits shortcuts.
    static func baseFamilies(in cocktails: [DB.Cocktail]) -> [SpiritFamily] {
        let used = Set(cocktails.filter { $0.library == nil }.compactMap { $0.baseStyle?.family })
        return SpiritFamily.allCases.filter { used.contains($0) }
    }
}

/// The cocktail list's filters, kept apart from the view so they can be tested.
struct CocktailListFilters {
    var base = CocktailFilter.all
    var template: CocktailTemplate?
    var favoritesOnly = false

    init(base: CocktailFilter = .all, template: CocktailTemplate? = nil, favoritesOnly: Bool = false) {
        self.base = base
        self.template = template
        self.favoritesOnly = favoritesOnly
    }

    /// The filters a sidebar shortcut starts with. No shortcut means no filters.
    init(shortcut: CocktailShortcut?) {
        self.init()
        switch shortcut {
        case .favorites: favoritesOnly = true
        case .template(let template): self.template = template
        case .family(let family): base = .family(family)
        case nil: break
        }
    }

    /// The cocktails that pass the filters and match the search (name or any ingredient), A–Z.
    func apply(to cocktails: [DB.Cocktail], search: String) -> [DB.Cocktail] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return cocktails
            .filter { cocktail in
                switch base {
                case .all: break
                case .family(let family): if cocktail.baseStyle?.family != family { return false }
                case .style(let style): if cocktail.baseStyle !== style { return false }
                }
                if let template, cocktail.template != template { return false }
                if favoritesOnly && !cocktail.isFavorite { return false }
                if query.isEmpty { return true }
                return cocktail.name.localizedCaseInsensitiveContains(query)
                    || (cocktail.ingredients ?? []).contains { $0.name.localizedCaseInsensitiveContains(query) }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// The Cocktails tab. Reads the new SwiftData database (data model refactor, phase 5).
///
/// Pass a `shortcut` to open the list already filtered (the iPad sidebar shortcuts). The filters
/// can still be changed from the toolbar; the shortcut only sets where the list starts.
struct CocktailListView: View {
    @Environment(\.modelContext) private var context
    @Query(animation: .default) private var allCocktails: [DB.Cocktail]
    /// Only My Library; libraries shared with you are shown separately.
    private var cocktails: [DB.Cocktail] { allCocktails.filter { $0.library == nil } }

    @State private var searchText = ""
    @State private var filter = CocktailFilter.all
    /// Only cocktails following this Cocktail Codex template, or all when nil.
    @State private var templateFilter: CocktailTemplate?
    @State private var favoritesOnly = false
    /// The cocktail shown in the right-hand column on a full-width iPad.
    @State private var selection: AnyHashable?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showAddCocktail = false
    @State private var showSettings = false
    @State private var cocktailToDelete: DB.Cocktail?
    @State private var errorMessage: String?
    #if DEBUG
    /// How many duplicate classics Remove Duplicate Classics just removed, to confirm it.
    @State private var duplicatesRemoved: Int?
    #endif
    /// Libraries other people share with you, listed in the More menu.
    @Query(sort: \DB.Library.name) private var libraries: [DB.Library]
    @State private var openLibrary: DB.Library?
    private var syncStatus = CloudSyncStatus.shared
    /// The sidebar shortcut this list was opened from, if any. Sets the title and starting filter.
    private let shortcut: CocktailShortcut?

    init(shortcut: CocktailShortcut? = nil) {
        self.shortcut = shortcut
        let start = CocktailListFilters(shortcut: shortcut)
        _filter = State(initialValue: start.base)
        _templateFilter = State(initialValue: start.template)
        _favoritesOnly = State(initialValue: start.favoritesOnly)
    }

    var body: some View {
        if AdaptiveLayout.usesIPadLayout(horizontalSizeClass) {
            // Full-width iPad: the list on the left, the selected recipe on the right.
            NavigationSplitView {
                cocktailList(inSplitView: true)
            } detail: {
                NavigationStack {
                    detailColumn
                }
            }
        } else {
            // iPhone and narrow iPad windows: the list, pushing to the recipe, as before.
            NavigationStack {
                cocktailList(inSplitView: false)
            }
        }
    }

    /// The recipe for the selected cocktail, or a prompt to pick one.
    @ViewBuilder
    private var detailColumn: some View {
        if let cocktail = selectedCocktail {
            CocktailDetailView(cocktail: cocktail)
                .id(cocktail.id)
        } else {
            ContentUnavailableView("Select a Cocktail", systemImage: "wineglass",
                                   description: Text("Choose a cocktail from the list to see its recipe."))
        }
    }

    /// The selected cocktail, if it still exists. Looked up in the query so a deleted cocktail
    /// (here, from the recipe screen, or on another device) clears the right-hand column.
    private var selectedCocktail: DB.Cocktail? {
        guard let selection else { return nil }
        return cocktails.first { AnyHashable($0) == selection }
    }

    /// The list and everything attached to it. In the split view, rows select instead of pushing.
    @ViewBuilder
    private func cocktailList(inSplitView: Bool) -> some View {
        let visible = visibleCocktails

        ListScreen(
            shortcut?.title ?? "My Cocktails",
            isEmpty: visible.isEmpty,
            emptyState: emptyState,
            addLabel: "Add Cocktail",
            onAdd: { showAddCocktail = true },
            favoritesOnly: $favoritesOnly,
            selection: inSplitView ? $selection : nil
        ) {
            ForEach(visible) { cocktail in
                Group {
                    if inSplitView {
                        // Selecting the row shows the recipe in the right-hand column.
                        CocktailRow(cocktail: cocktail) {
                            run { try CocktailStore(context: context).toggleFavorite(cocktail) }
                        }
                    } else {
                        NavigationLink(value: cocktail) {
                            CocktailRow(cocktail: cocktail) {
                                run { try CocktailStore(context: context).toggleFavorite(cocktail) }
                            }
                        }
                    }
                }
                .tag(AnyHashable(cocktail))
                .deleteSwipeAction { cocktailToDelete = cocktail }
                .favoriteSwipeAction(isFavorite: cocktail.isFavorite) {
                    run { try CocktailStore(context: context).toggleFavorite(cocktail) }
                }
            }
        } moreMenu: {
            Picker(selection: $filter) {
                Text("All Cocktails").tag(CocktailFilter.all)
                ForEach(familiesInUse) { family in
                    Section(family.displayName) {
                        Text("All \(family.displayName)").tag(CocktailFilter.family(family))
                        ForEach(stylesInUse(in: family)) { style in
                            Text(style.name).tag(CocktailFilter.style(style))
                        }
                    }
                }
            } label: {
                Label("Base Spirit", systemImage: "line.3.horizontal.decrease.circle")
            }
            .pickerStyle(.menu)

            Picker(selection: $templateFilter) {
                Text("All Templates").tag(nil as CocktailTemplate?)
                ForEach(templatesInUse) { template in
                    TemplateLabel(template: template).tag(template as CocktailTemplate?)
                }
            } label: {
                Label("Template", systemImage: "square.grid.3x2")
            }
            .pickerStyle(.menu)

            let sharedWithYou = libraries.filter { !$0.isOwned }
            if !sharedWithYou.isEmpty {
                Section("Shared With You") {
                    ForEach(sharedWithYou) { library in
                        Button {
                            openLibrary = library
                        } label: {
                            Label(library.name, systemImage: "person.2")
                        }
                    }
                }
            }

            Divider()
            Button {
                showSettings = true
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }

            #if DEBUG
            Button(role: .destructive) {
                run { duplicatesRemoved = try ModelSeeder.removeDuplicateBuiltInCocktails(context: context) }
            } label: {
                Label("Remove Duplicate Classics (Debug)", systemImage: "square.on.square")
            }
            #endif

            if !houseFavoritesAdded {
                Divider()
                Button {
                    run { try ModelSeeder.addHouseFavorites(context: context) }
                } label: {
                    Label("Add Our Favorite Cocktails", systemImage: "heart")
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search names and ingredients")
        .navigationDestination(for: DB.Cocktail.self) { cocktail in
            CocktailDetailView(cocktail: cocktail)
        }
        .navigationDestination(item: $openLibrary) { library in
            SharedLibraryView(library: library)
        }
        .sheet(isPresented: $showAddCocktail) {
            AddEditCocktailRecipeView()
        }
        .sheet(isPresented: $showSettings) {
            PartSizeSettingsView()
        }
        .confirmDelete($cocktailToDelete) { cocktail in
            "Are you sure you want to delete \(cocktail.name)?"
        } onDelete: { cocktail in
            run { try CocktailStore(context: context).delete(cocktail) }
        }
        .alert("Something Went Wrong", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
        #if DEBUG
        .alert("Duplicate Classics", isPresented: Binding(
            get: { duplicatesRemoved != nil },
            set: { if !$0 { duplicatesRemoved = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            let count = duplicatesRemoved ?? 0
            Text(count == 0 ? "No duplicates found." : "Removed \(count) duplicate \(count == 1 ? "classic" : "classics").")
        }
        #endif
        .alert("No Longer Shared", isPresented: Binding(
            get: { syncStatus.notice != nil },
            set: { if !$0 { syncStatus.notice = nil } }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(syncStatus.notice ?? "")
        }
    }

    // MARK: Filtering and sorting

    private var visibleCocktails: [DB.Cocktail] {
        CocktailListFilters(base: filter, template: templateFilter, favoritesOnly: favoritesOnly)
            .apply(to: cocktails, search: searchText)
    }

    /// Templates at least one cocktail follows, in Cocktail Codex order.
    private var templatesInUse: [CocktailTemplate] {
        let used = Set(cocktails.compactMap(\.template))
        return CocktailTemplate.allCases.filter { used.contains($0) }
    }

    /// Families that at least one cocktail uses as its base, in display order.
    private var familiesInUse: [SpiritFamily] {
        let used = Set(cocktails.compactMap { $0.baseStyle?.family })
        return SpiritFamily.allCases.filter { used.contains($0) }
    }

    /// Base styles in use within a family, in display order.
    private func stylesInUse(in family: SpiritFamily) -> [DB.SpiritStyle] {
        var seen = Set<UUID>()
        return cocktails
            .compactMap(\.baseStyle)
            .filter { $0.family == family && seen.insert($0.id).inserted }
            .sorted(by: StyleStore.displayOrder)
    }

    private var houseFavoritesAdded: Bool {
        let names = Set(SeedData.favorites.map(\.name))
        return cocktails.contains { names.contains($0.name) }
    }

    private var emptyState: EmptyState {
        if cocktails.isEmpty {
            return EmptyState(title: "No Cocktails Yet", systemImage: "wineglass",
                              message: "Add your first recipe to start your collection.", actionTitle: "Add a Cocktail")
        }
        return EmptyState(title: "No Matches", systemImage: "magnifyingglass",
                          message: "No cocktails match your search, base spirit or template filter.")
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// One cocktail in the list: photo, name, base spirit, and a heart to favorite it.
struct CocktailRow: View {
    let cocktail: DB.Cocktail
    /// Called when the heart is tapped. Leave out to show the heart beside the name instead, with no button.
    let onToggleFavorite: (() -> Void)?

    init(cocktail: DB.Cocktail, onToggleFavorite: (() -> Void)? = nil) {
        self.cocktail = cocktail
        self.onToggleFavorite = onToggleFavorite
    }

    var body: some View {
        ItemRow(
            cocktail.name,
            subtitle: cocktail.baseStyle?.name,
            thumbnail: Thumbnail(data: cocktail.photo, placeholder: .cocktail),
            isFavorite: onToggleFavorite == nil && cocktail.isFavorite
        ) {
            if let onToggleFavorite {
                FavoriteButton(isFavorite: cocktail.isFavorite, action: onToggleFavorite)
            }
        }
    }
}

#Preview {
    let container = try! CocktailModelContainer.make(inMemory: true)
    try? ModelSeeder.seedBuiltIns(context: container.mainContext, defaults: nil)
    return CocktailListView()
        .modelContainer(container)
}
