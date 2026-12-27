//
//  ShopCatalog.swift
//  Grain
//

import Foundation

/// The shop's shelves. Each starts with one free default that's always owned.
nonisolated enum ShopCategory: String, Codable, CaseIterable, Identifiable, CodingKeyRepresentable {
    case desk, jar, window

    var id: String { rawValue }

    /// Tab title.
    var title: String {
        switch self {
        case .desk: "Desk"
        case .jar: "Jar"
        case .window: "Window"
        }
    }

    /// Longer name, for headers and accessibility.
    var fullTitle: String {
        switch self {
        case .desk: "Desk & Coaster"
        case .jar: "Jar & Cork"
        case .window: "Window View"
        }
    }
}

/// One thing you can buy. Prices stay small to match an economy of +1 overflow coins and +5 bonuses.
nonisolated struct ShopItem: Identifiable, Equatable {
    /// Stable id saved in state.json, e.g. "desk.darkWalnut".
    let id: String
    let category: ShopCategory
    let name: String
    /// 0 for the category's default.
    let price: Int
    /// A short line under the name.
    let detail: String
    /// sRGB hex colors for the preview swatch (one to four).
    let swatch: [UInt32]

    var isFree: Bool { price == 0 }
}

nonisolated enum ShopCatalog {
    static let items: [ShopItem] = [
        // Desk & Coaster
        ShopItem(id: "desk.warmOak", category: .desk, name: "Warm Oak", price: 0,
                 detail: "Honey-toned oak", swatch: [0xC99C68, 0xB0834F]),
        ShopItem(id: "desk.darkWalnut", category: .desk, name: "Dark Walnut", price: 8,
                 detail: "Deep, quiet brown", swatch: [0x6A4733, 0x523627]),
        ShopItem(id: "desk.matteCedar", category: .desk, name: "Matte Cedar", price: 10,
                 detail: "Reddish, soft grain", swatch: [0xA96A44, 0x8C5434]),
        ShopItem(id: "desk.forestFelt", category: .desk, name: "Forest Felt Mat", price: 12,
                 detail: "A felt mat on the desk", swatch: [0x445E48, 0x37503C]),
        // Jar & Cork
        ShopItem(id: "jar.clear", category: .jar, name: "Clear Glass & Natural Cork", price: 0,
                 detail: "The classic jar", swatch: [0xE6ECEC, 0xC49A6C]),
        ShopItem(id: "jar.amber", category: .jar, name: "Warm Amber Tint", price: 10,
                 detail: "Glass with a honey cast", swatch: [0xE2B878, 0xC49A6C]),
        ShopItem(id: "jar.frosted", category: .jar, name: "Frosted Matte Glass", price: 12,
                 detail: "Softly diffused glass", swatch: [0xEDEAE4, 0xD9D4CB]),
        ShopItem(id: "jar.brassCork", category: .jar, name: "Brass-Rimmed Cork", price: 15,
                 detail: "A matte brass collar", swatch: [0xB08A48, 0xC49A6C]),
        // Window View
        ShopItem(id: "window.auto", category: .window, name: "Auto-Season", price: 0,
                 detail: "Follows the calendar", swatch: [0xDDE6EE, 0xEFC6D0, 0x7FA35A, 0xD0753A]),
        ShopItem(id: "window.winter", category: .window, name: "Winter Snow", price: 8,
                 detail: "Snow and fairy lights", swatch: [0xE4EBF0, 0x6F8B98]),
        ShopItem(id: "window.spring", category: .window, name: "Spring Rain", price: 8,
                 detail: "Cherry blossom", swatch: [0xF0C9D3, 0x7FA35A]),
        ShopItem(id: "window.summer", category: .window, name: "Golden Summer", price: 10,
                 detail: "Evergreen and warm light", swatch: [0x5F8A43, 0xE6C56B]),
        ShopItem(id: "window.autumn", category: .window, name: "Crisp Autumn", price: 10,
                 detail: "Copper leaves", swatch: [0xC9622D, 0xE3A447]),
    ]

    static func item(_ id: String) -> ShopItem? { items.first { $0.id == id } }

    static func items(in category: ShopCategory) -> [ShopItem] { items.filter { $0.category == category } }

    /// The free item each category starts with.
    static func defaultItem(for category: ShopCategory) -> ShopItem {
        items.first { $0.category == category && $0.isFree }!
    }

    static var defaultIDs: Set<String> { Set(ShopCategory.allCases.map { defaultItem(for: $0).id }) }
}
