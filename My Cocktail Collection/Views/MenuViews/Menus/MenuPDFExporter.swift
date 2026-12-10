//
//  MenuPDFExporter.swift
//  My Cocktail Collection
//
//  Menu PDF export: a menu as a printable PDF in one of two layouts.
//  Recipe Menu keeps the amounts, as the menu has always been shared.
//  Bar Menu lists each cocktail's ingredients without amounts, like a cocktail bar's menu.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Which layout a menu PDF uses.
enum MenuPDFStyle: String, CaseIterable, Identifiable, Sendable {
    /// Every cocktail with its ingredients in parts: "2 parts Gin · ¾ part Lime Juice".
    case recipe
    /// Every cocktail with its ingredients and no amounts: "Gin, Lime Juice, Simple Syrup".
    case bar

    var id: String { rawValue }

    /// The name shown in the Export PDF menu and added to the file name.
    var title: String {
        switch self {
        case .recipe: return "Recipe Menu"
        case .bar: return "Bar Menu"
        }
    }

    var systemImage: String {
        switch self {
        case .recipe: return "list.number"
        case .bar: return "menucard"
        }
    }
}

/// Builds menu PDFs. Works from plain values, so the PDF can be drawn off the main thread.
enum MenuPDFExporter {
    /// One cocktail as it appears on the page.
    struct Item: Equatable, Sendable {
        let name: String
        let ingredients: String
    }

    // MARK: Page geometry (US Letter, in points)

    static let pageSize = CGSize(width: 612, height: 792)
    static let margin: CGFloat = 54
    /// Space kept at the bottom of each page for the page number.
    static let footerHeight: CGFloat = 24
    /// Space between two cocktails.
    static let itemSpacing: CGFloat = 18

    static var contentWidth: CGFloat { pageSize.width - margin * 2 }
    static var contentHeight: CGFloat { pageSize.height - margin * 2 - footerHeight }

    // MARK: Text

    /// A cocktail's ingredients for a bar menu: names only, in recipe order, no amounts.
    /// Garnishes are listed; optional ingredients and repeated names are left out.
    static func barIngredientSummary(for cocktail: DB.Cocktail) -> String {
        var seen = Set<String>()
        return cocktail.orderedIngredients
            .filter { !$0.isOptional }
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .joined(separator: ", ")
    }

    /// The menu's cocktails in menu order, with their ingredients for the chosen layout.
    static func items(for menu: DB.Menu, style: MenuPDFStyle) -> [Item] {
        menu.orderedEntries.compactMap(\.cocktail).map { cocktail in
            switch style {
            case .recipe:
                return Item(name: cocktail.name, ingredients: MenuExporter.ingredientSummary(for: cocktail))
            case .bar:
                return Item(name: cocktail.name, ingredients: barIngredientSummary(for: cocktail))
            }
        }
    }

    /// A safe file name: "Friday Night - Bar Menu.pdf". Slashes and colons are removed.
    static func fileName(for menuName: String, style: MenuPDFStyle) -> String {
        let safeName = menuName
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: ":", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(safeName.isEmpty ? "Menu" : safeName) - \(style.title).pdf"
    }

    // MARK: Pages

    /// Splits cocktails into pages so no cocktail is cut in two.
    /// - Parameters:
    ///   - itemHeights: The height of each cocktail, in order.
    ///   - firstPageHeight: Room on the first page, after the menu's title.
    ///   - pageHeight: Room on every later page.
    /// - Returns: The indexes of the cocktails on each page. Always at least one page.
    static func pageBreaks(itemHeights: [CGFloat], firstPageHeight: CGFloat, pageHeight: CGFloat,
                           spacing: CGFloat = itemSpacing) -> [[Int]] {
        var pages: [[Int]] = [[]]
        var used: CGFloat = 0
        for (index, height) in itemHeights.enumerated() {
            let room = pages.count == 1 ? firstPageHeight : pageHeight
            let needed = pages[pages.count - 1].isEmpty ? height : used + spacing + height
            if needed <= room || pages[pages.count - 1].isEmpty {
                // It fits, or the page is empty: a cocktail taller than a page still gets one.
                pages[pages.count - 1].append(index)
                used = needed
            } else {
                pages.append([index])
                used = height
            }
        }
        return pages
    }

    /// The cocktails on each page of the PDF.
    static func pages(title: String, items: [Item], style: MenuPDFStyle) -> [[Item]] {
        let heights = items.map { height(of: itemText($0, style: style)) }
        let firstPage = contentHeight - titleBlockHeight(title, style: style)
        return pageBreaks(itemHeights: heights, firstPageHeight: firstPage, pageHeight: contentHeight)
            .map { $0.map { items[$0] } }
    }

    // MARK: Drawing

    /// The menu as a PDF.
    static func data(for menu: DB.Menu, style: MenuPDFStyle) -> Data {
        data(title: menu.name, items: items(for: menu, style: style), style: style)
    }

    /// A PDF from a title and cocktails: the title on the first page, then the cocktails, with page numbers.
    static func data(title: String, items: [Item], style: MenuPDFStyle) -> Data {
        let displayTitle = title.isEmpty ? "Menu" : title
        let layout = pages(title: displayTitle, items: items, style: style)

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "\(displayTitle) – \(style.title)",
            kCGPDFContextCreator as String: "My Cocktail Collection"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize), format: format)

        return renderer.pdfData { context in
            for (pageIndex, pageItems) in layout.enumerated() {
                context.beginPage()
                var y = margin
                if pageIndex == 0 {
                    y = drawTitle(displayTitle, style: style, top: y)
                }
                for (index, item) in pageItems.enumerated() {
                    if index > 0 { y += itemSpacing }
                    let text = itemText(item, style: style)
                    let textHeight = height(of: text)
                    text.draw(with: CGRect(x: margin, y: y, width: contentWidth, height: textHeight),
                              options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                    y += textHeight
                }
                if layout.count > 1 {
                    drawPageNumber(pageIndex + 1, of: layout.count)
                }
            }
        }
    }

    /// Writes the PDF to a temporary folder, ready to share.
    /// - Returns: Where the file was written.
    @discardableResult
    static func writeFile(title: String, items: [Item], style: MenuPDFStyle,
                          folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("Menu PDFs", isDirectory: true)) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(fileName(for: title, style: style))
        try data(title: title, items: items, style: style).write(to: file, options: .atomic)
        return file
    }

    // MARK: Fonts and text

    private static func serif(_ size: CGFloat, weight: UIFont.Weight = .regular, italic: Bool = false) -> UIFont {
        var descriptor = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        descriptor = descriptor.withDesign(.serif) ?? descriptor
        if italic, let slanted = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) {
            descriptor = slanted
        }
        return UIFont(descriptor: descriptor, size: size)
    }

    private static func paragraph(_ alignment: NSTextAlignment, spacingAfter: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.paragraphSpacing = spacingAfter
        style.lineBreakMode = .byWordWrapping
        return style
    }

    /// A cocktail's name and ingredients as one block, so they always stay on the same page.
    static func itemText(_ item: Item, style: MenuPDFStyle) -> NSAttributedString {
        let text = NSMutableAttributedString()
        switch style {
        case .recipe:
            text.append(NSAttributedString(string: item.name, attributes: [
                .font: serif(16, weight: .semibold),
                .foregroundColor: UIColor.black,
                .paragraphStyle: paragraph(.left, spacingAfter: 3)
            ]))
            if !item.ingredients.isEmpty {
                text.append(NSAttributedString(string: "\n" + item.ingredients, attributes: [
                    .font: serif(12),
                    .foregroundColor: UIColor.darkGray,
                    .paragraphStyle: paragraph(.left)
                ]))
            }
        case .bar:
            text.append(NSAttributedString(string: item.name.uppercased(), attributes: [
                .font: serif(15, weight: .semibold),
                .foregroundColor: UIColor.black,
                .kern: 1.5,
                .paragraphStyle: paragraph(.center, spacingAfter: 3)
            ]))
            if !item.ingredients.isEmpty {
                text.append(NSAttributedString(string: "\n" + item.ingredients, attributes: [
                    .font: serif(12, italic: true),
                    .foregroundColor: UIColor.darkGray,
                    .paragraphStyle: paragraph(.center)
                ]))
            }
        }
        return text
    }

    private static func titleText(_ title: String) -> NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .font: serif(28, weight: .bold),
            .foregroundColor: UIColor.black,
            .paragraphStyle: paragraph(.center)
        ])
    }

    /// Space between the title and its rule, and between the rule and the first cocktail.
    private static let titleGap: CGFloat = 12
    private static let ruleGap: CGFloat = 24

    private static func titleBlockHeight(_ title: String, style: MenuPDFStyle) -> CGFloat {
        height(of: titleText(title)) + titleGap + 1 + ruleGap
    }

    /// Draws the title and a short rule under it. Returns where the first cocktail starts.
    private static func drawTitle(_ title: String, style: MenuPDFStyle, top: CGFloat) -> CGFloat {
        let text = titleText(title)
        let textHeight = height(of: text)
        text.draw(with: CGRect(x: margin, y: top, width: contentWidth, height: textHeight),
                  options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let ruleY = top + textHeight + titleGap
        let ruleWidth: CGFloat = 120
        let rule = UIBezierPath()
        rule.move(to: CGPoint(x: (pageSize.width - ruleWidth) / 2, y: ruleY))
        rule.addLine(to: CGPoint(x: (pageSize.width + ruleWidth) / 2, y: ruleY))
        rule.lineWidth = 1
        UIColor.gray.setStroke()
        rule.stroke()
        return ruleY + 1 + ruleGap
    }

    private static func drawPageNumber(_ page: Int, of count: Int) {
        let text = NSAttributedString(string: "\(page) of \(count)", attributes: [
            .font: serif(10),
            .foregroundColor: UIColor.gray,
            .paragraphStyle: paragraph(.center)
        ])
        let textHeight = height(of: text)
        let y = pageSize.height - margin - textHeight
        text.draw(with: CGRect(x: margin, y: y, width: contentWidth, height: textHeight),
                  options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }

    /// The height a block of text needs at the page's content width.
    static func height(of text: NSAttributedString) -> CGFloat {
        let bounds = text.boundingRect(with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return ceil(bounds.height)
    }
}

// MARK: - Sharing

/// A menu PDF for the share sheet. The PDF is only drawn when it's shared, not each time the menu appears.
struct MenuPDF: Transferable {
    let title: String
    let items: [MenuPDFExporter.Item]
    let style: MenuPDFStyle

    init(menu: DB.Menu, style: MenuPDFStyle) {
        self.title = menu.name
        self.items = MenuPDFExporter.items(for: menu, style: style)
        self.style = style
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { pdf in
            SentTransferredFile(try MenuPDFExporter.writeFile(title: pdf.title, items: pdf.items, style: pdf.style))
        }
    }
}
