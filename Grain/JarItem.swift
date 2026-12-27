//
//  JarItem.swift
//  Grain
//

import AppKit

/// The keepsakes that can be dropped into the jar.
///
/// `rawValue` is the bundled `.usdz` resource name, so `dumbell` keeps the asset's spelling.
enum JarItem: String, CaseIterable, Identifiable {
    case code
    case bird
    case book
    case dumbell
    case piano

    var id: String { rawValue }

    var resourceName: String { rawValue }

    var displayName: String {
        switch self {
        case .code: "Clawd"
        case .bird: "Birdie"
        case .book: "Books"
        case .dumbell: "Dumbbell"
        case .piano: "Piano"
        }
    }

    var systemImage: String {
        switch self {
        case .code: "chevron.left.forwardslash.chevron.right"
        case .bird: "figure.badminton"
        case .book: "books.vertical"
        case .dumbell: "dumbbell"
        case .piano: "pianokeys"
        }
    }

    /// Matte color used only when the model ships without its own colors or textures.
    var fallbackColor: NSColor {
        switch self {
        case .code: GrainPalette.terracotta
        case .bird: GrainPalette.warmWhite
        case .book: GrainPalette.forestGreen
        case .dumbell: GrainPalette.forestGreen
        case .piano: GrainPalette.honeyYellow
        }
    }

    /// Mass in kilograms. Kept in a narrow band on purpose: large mass ratios make stacked rigid bodies jitter.
    var mass: CGFloat {
        switch self {
        case .code: 0.12
        case .bird: 0.06
        case .book: 0.20
        case .dumbell: 0.30
        case .piano: 0.18
        }
    }
}
