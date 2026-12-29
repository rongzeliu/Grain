//
//  CreditsView.swift
//  Grain
//

import SwiftUI

/// The method behind Grain and the third-party assets it uses, grouped like CREDITS.md. Opened from Grain ▸ Credits….
struct CreditsView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Credit: Identifiable {
        let title: String
        let detail: String
        let url: URL?
        /// For CC BY assets: shows the license link, followed by this note of changes when it isn't empty.
        var license: String? = nil
        var id: String { title }
    }

    private static let ccBy = URL(string: "http://creativecommons.org/licenses/by/4.0/")!

    private static let method: [Credit] = [
        Credit(title: "Harada Method", detail: "by Takashi Harada · Inspired Grain's pillars and small goals", url: nil),
    ]

    private static let models: [Credit] = [
        Credit(title: "Dumbbells", detail: "by IBRA", url: URL(string: "https://skfb.ly/6WW6w")),
        Credit(title: "Mini Piano", detail: "by ElOsitoAzul", url: URL(string: "https://skfb.ly/ovtB9")),
        Credit(title: "Dining Room Furniture - With Materials", detail: "by ATD-London",
               url: URL(string: "https://skfb.ly/6RHpK"),
               license: "Modified: table isolated and baked into the desk scene."),
        Credit(title: "Old Books Stack / Spell Books - Low Poly", detail: "by wallstreetgoat",
               url: URL(string: "https://skfb.ly/pQICJ"), license: ""),
    ]

    private static let originals: [Credit] = [
        Credit(title: "Bird", detail: "Original model made for Grain", url: nil),
    ]

    private static let printables: [Credit] = [
        Credit(title: "Simple Claude Code Mascot - Clawd", detail: "by akmiller01", url: nil,
               license: "Modified: converted to USDZ and scaled."),
    ]

    private static let textures: [Credit] = [
        Credit(title: "Beige Wall 001", detail: "by Dimitrios Savva and Rico Cilliers · Walls · CC0",
               url: URL(string: "https://polyhaven.com/a/beige_wall_001")),
        Credit(title: "Chinese Cedar Bark", detail: "by Charlotte Baglioni · Coaster rim · CC0",
               url: URL(string: "https://polyhaven.com/a/chinese_cedar_bark")),
        Credit(title: "Curly Teddy Natural", detail: "by Rico Cilliers and colormass · Forest felt mat · CC0",
               url: URL(string: "https://polyhaven.com/a/curly_teddy_natural")),
        Credit(title: "Oak Veneer 04", detail: "by Jenelle van Heerden · Desk, shelves and window · CC0",
               url: URL(string: "https://polyhaven.com/a/oak_veneer_04")),
    ]

    private static let sounds: [Credit] = [
        Credit(title: "Click", detail: "Counter tick",
               url: URL(string: "https://pixabay.com/sound-effects/film-special-effects-click-345983/")),
        Credit(title: "Thwop", detail: "Lid seal",
               url: URL(string: "https://pixabay.com/sound-effects/film-special-effects-thwop-91757/")),
        Credit(title: "Short Success Sound – Glockenspiel Treasure Video Game", detail: "Success / stars",
               url: URL(string: "https://pixabay.com/de/sound-effects/film-spezialeffekte-short-success-sound-glockenspiel-treasure-video-game-6346/")),
        Credit(title: "Bubble Pop", detail: "Drop", url: nil),
        Credit(title: "Tink and Thud", detail: "by freesound_community · Contact sounds · No attribution required", url: nil),
        Credit(title: "Poof", detail: "by freesound_community · Overflow keepsake vanishing", url: nil),
        Credit(title: "Coin", detail: "by freesound_gamestudio · Coin landing", url: nil),
        Credit(title: "Writing with Pencil", detail: "by Sarthak Raj (sarthakraj_308) · Calendar pencil strokes",
               url: URL(string: "https://pixabay.com/sound-effects/film-special-effects-writing-with-pencil-290381/")),
        Credit(title: "Book Foley Finger Slide 1", detail: "by floraphonic · Slide transitions",
               url: URL(string: "https://pixabay.com/sound-effects/film-special-effects-book-foley-finger-slide-1-186130/")),
        Credit(title: "Air Whoosh", detail: "by Advik Singh (Scratchonix) · Falling grain air",
               url: URL(string: "https://pixabay.com/sound-effects/film-special-effects-air-whoosh-380651/")),
    ]

    /// Warm parchment, #F6EFE4.
    private static let parchment = Color(red: 0xF6 / 255, green: 0xEF / 255, blue: 0xE4 / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Credits")
                    .font(.system(size: 22, weight: .regular, design: .serif))
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GrainUI.ink.opacity(0.6))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 4)

            Text("Grain is made with these ideas and generously shared assets.")
                .font(.system(size: 12))
                .foregroundStyle(GrainUI.ink.opacity(0.55))
                .padding(.horizontal, 22)
                .padding(.bottom, 14)

            Hairline()
            // Scrolls once the list outgrows the window (the main window can be as short as 560 pt).
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    section("Goal Setting", source: "Method", credits: Self.method)
                    Hairline()
                    section("3D Models", source: "Sketchfab", credits: Self.models)
                    Hairline()
                    section("3D Models", source: "Printables", credits: Self.printables)
                    Hairline()
                    section("3D Models", source: "Original", credits: Self.originals)
                    Hairline()
                    section("Sound Effects", source: "Pixabay", credits: Self.sounds)
                    Hairline()
                    section("Textures", source: "Poly Haven", credits: Self.textures)
                }
            }
            .scrollIndicators(.automatic)
            .frame(maxHeight: 420)
        }
        .padding(.bottom, 10)
        .frame(width: 400)
        .foregroundStyle(GrainUI.ink)
        .background(Self.parchment)
        .environment(\.colorScheme, .light)
    }

    private func section(_ title: String, source: String, credits: [Credit]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(1.2)
                Text(source)
                    .font(.system(size: 11))
                    .foregroundStyle(GrainUI.ink.opacity(0.45))
            }
            .foregroundStyle(GrainUI.ink.opacity(0.7))

            ForEach(credits) { credit in
                VStack(alignment: .leading, spacing: 1) {
                    if let url = credit.url {
                        Link(destination: url) {
                            Text(credit.title)
                                .font(.system(size: 13, weight: .medium, design: .serif))
                                .underline(color: GrainUI.ink.opacity(0.25))
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(GrainUI.ink)
                        .help(url.absoluteString)
                        .pointerStyle(.link)
                    } else {
                        Text(credit.title)
                            .font(.system(size: 13, weight: .medium, design: .serif))
                    }
                    Text(credit.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(GrainUI.ink.opacity(0.5))
                    if let license = credit.license {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Link("CC BY 4.0", destination: Self.ccBy)
                                .underline(color: GrainUI.ink.opacity(0.25))
                                .foregroundStyle(GrainUI.ink.opacity(0.7))
                                .help(Self.ccBy.absoluteString)
                                .pointerStyle(.link)
                            if !license.isEmpty {
                                Text("· \(license)")
                                    .foregroundStyle(GrainUI.ink.opacity(0.5))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .font(.system(size: 11))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }
}

private struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(GrainUI.ink.opacity(0.08))
            .frame(height: 1)
            .padding(.horizontal, 22)
    }
}
