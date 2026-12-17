//
//  CollectionBackup.swift
//  My Cocktail Collection
//
//  A backup of everything that's yours, as one readable JSON file: spirit types, cocktails with their
//  ingredients, My Bar, menus, and the settings that follow you between devices. Photos are included.
//  Libraries other people share with you aren't: they're theirs, and they come back from iCloud.
//
//  The backup doesn't depend on iCloud, so it's a safe copy before changing how sync works. It's a
//  plain snapshot of the database, kept apart from the database's own classes, so the file's format
//  only changes when `formatVersion` does.
//

import CoreTransferable
import Foundation
import SwiftData
import UniformTypeIdentifiers

struct CollectionBackup: Codable, Equatable {
    /// Goes up when the file's layout changes, so a future restore knows how to read older files.
    static let currentFormatVersion = 1

    var formatVersion = CollectionBackup.currentFormatVersion
    var createdAt: Date
    var appVersion: String
    var dataModelVersion: String
    var spiritTypes: [SpiritType]
    var cocktails: [Cocktail]
    var bottles: [Bottle]
    var menus: [Menu]
    var settings: Settings

    // MARK: What's in the file

    struct SpiritType: Codable, Equatable {
        var id: UUID
        var name: String
        var family: String
        var isBuiltIn: Bool
        var dateAdded: Date
    }

    struct Cocktail: Codable, Equatable {
        var id: UUID
        var name: String
        var source: String
        /// The `id` of its base spirit type.
        var baseSpiritTypeID: UUID?
        var template: String?
        var ingredients: [Ingredient]
        var method: String
        var originalIngredientsText: String?
        var needsIngredientReview: Bool
        var rating: Int
        var isFavorite: Bool
        var photo: Data?
        var dateAdded: Date
    }

    struct Ingredient: Codable, Equatable {
        var position: Int
        var name: String
        var amount: Double?
        var amountMax: Double?
        var unit: String
        var note: String?
        var isGarnish: Bool
        var isOptional: Bool
        /// The `id` of the spirit type it uses, if any.
        var spiritTypeID: UUID?
    }

    struct Bottle: Codable, Equatable {
        var id: UUID
        var brand: String
        /// The `id` of its spirit type.
        var spiritTypeID: UUID?
        var stockLevel: Int
        var bottleCount: Int
        var notes: String
        var isFavorite: Bool
        var rating: Int
        var photo: Data?
        var dateAdded: Date
    }

    struct Menu: Codable, Equatable {
        var id: UUID
        var name: String
        var notes: String
        var dateCreated: Date
        /// The `id`s of its cocktails, in menu order.
        var cocktailIDs: [UUID]
    }

    struct Settings: Codable, Equatable {
        var partSize: String?
        var deletedBuiltInIDs: [UUID]
    }

    // MARK: Making a backup

    /// A snapshot of My Library and My Bar in `context`, with settings from `defaults`.
    init(context: ModelContext, defaults: UserDefaults? = .standard, createdAt: Date = Date()) throws {
        self.createdAt = createdAt
        appVersion = AppInfo.versionLine()
        dataModelVersion = AppInfo.dataModelVersion

        let byName = { (first: String, second: String) in first.localizedCaseInsensitiveCompare(second) == .orderedAscending }
        spiritTypes = try context.fetch(FetchDescriptor<DB.SpiritStyle>())
            .filter { $0.library == nil }
            .sorted { byName($0.name, $1.name) }
            .map(SpiritType.init)
        cocktails = try context.fetch(FetchDescriptor<DB.Cocktail>())
            .filter { $0.library == nil }
            .sorted { byName($0.name, $1.name) }
            .map(Cocktail.init)
        bottles = try context.fetch(FetchDescriptor<DB.Bottle>())
            .sorted { byName($0.brand, $1.brand) }
            .map(Bottle.init)
        menus = try context.fetch(FetchDescriptor<DB.Menu>())
            .filter { $0.library == nil }
            .sorted { $0.dateCreated < $1.dateCreated }
            .map(Menu.init)
        settings = Settings(partSize: defaults?.string(forKey: PartSize.storageKey),
                            deletedBuiltInIDs: BuiltInDeletions.ids(in: defaults).sorted { $0.uuidString < $1.uuidString })
    }

    // MARK: The file

    /// "My Cocktail Collection Backup 2026-12-17.json"
    static func fileName(on date: Date = Date()) -> String {
        let day = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        return "My Cocktail Collection Backup \(date.formatted(day)).json"
    }

    /// Readable JSON: indented, keys in a fixed order, dates as text, photos as Base64.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Self.dateFormat))
        }
        return try encoder.encode(self)
    }

    static func decoded(from data: Data) throws -> CollectionBackup {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: dateFormat)
        }
        return try decoder.decode(CollectionBackup.self, from: data)
    }

    /// Dates as text to the millisecond, e.g. "2026-12-17T18:30:58.123Z", so the order things were
    /// added is kept (the standard ISO 8601 encoding drops fractions of a second).
    private static let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// Writes the backup to `folder` and returns the file's address.
    func write(to folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(Self.fileName(on: createdAt))
        try encoded().write(to: url, options: .atomic)
        return url
    }
}

// MARK: - From the database

private extension CollectionBackup.SpiritType {
    init(_ style: DB.SpiritStyle) {
        self.init(id: style.id, name: style.name, family: style.familyRaw, isBuiltIn: style.isBuiltIn, dateAdded: style.dateAdded)
    }
}

private extension CollectionBackup.Cocktail {
    init(_ cocktail: DB.Cocktail) {
        self.init(id: cocktail.id, name: cocktail.name, source: cocktail.sourceRaw, baseSpiritTypeID: cocktail.baseStyle?.id,
                  template: cocktail.templateRaw, ingredients: cocktail.orderedIngredients.map(CollectionBackup.Ingredient.init),
                  method: cocktail.method, originalIngredientsText: cocktail.originalIngredientsText,
                  needsIngredientReview: cocktail.needsIngredientReview, rating: cocktail.rating,
                  isFavorite: cocktail.isFavorite, photo: cocktail.photo, dateAdded: cocktail.dateAdded)
    }
}

private extension CollectionBackup.Ingredient {
    init(_ ingredient: DB.RecipeIngredient) {
        self.init(position: ingredient.position, name: ingredient.name, amount: ingredient.amount, amountMax: ingredient.amountMax,
                  unit: ingredient.unitRaw, note: ingredient.note, isGarnish: ingredient.isGarnish,
                  isOptional: ingredient.isOptional, spiritTypeID: ingredient.style?.id)
    }
}

private extension CollectionBackup.Bottle {
    init(_ bottle: DB.Bottle) {
        self.init(id: bottle.id, brand: bottle.brand, spiritTypeID: bottle.style?.id, stockLevel: bottle.stockLevelRaw,
                  bottleCount: bottle.bottleCount, notes: bottle.notes, isFavorite: bottle.isFavorite,
                  rating: bottle.rating, photo: bottle.photo, dateAdded: bottle.dateAdded)
    }
}

private extension CollectionBackup.Menu {
    init(_ menu: DB.Menu) {
        self.init(id: menu.id, name: menu.name, notes: menu.notes, dateCreated: menu.dateCreated,
                  cocktailIDs: menu.orderedEntries.compactMap { $0.cocktail?.id })
    }
}

// MARK: - Sharing

/// The backup as a file for the share sheet (Save to Files, AirDrop…). It's made when you share it,
/// not when the screen opens, so a big collection with photos doesn't slow Settings down.
struct CollectionBackupFile: Transferable {
    let container: ModelContainer

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let backup = try CollectionBackup(context: ModelContext(file.container))
            return SentTransferredFile(try backup.write(to: FileManager.default.temporaryDirectory))
        }
    }
}
