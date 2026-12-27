//
//  ShopDrawerView.swift
//  Grain
//

import SwiftUI

/// The shop: a frosted parchment drawer beside the sidebar, opened from the coin counter. Three shelves (Desk, Jar,
/// Window), each item with a small swatch and either its price, Equip, or Equipped.
struct ShopDrawerView: View {
    let store: GoalStore
    let onClose: () -> Void
    @State private var category: ShopCategory = .desk

    static let width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Shop")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(GrainUI.ink.opacity(0.9))
                    Text(category.fullTitle)
                        .font(.system(size: 11))
                        .foregroundStyle(GrainUI.ink.opacity(0.5))
                }
                Spacer()
                HStack(spacing: 4) {
                    CoinGlyph(size: 11)
                    Text("\(store.coins)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(0.65))
                        .contentTransition(.numericText(value: Double(store.coins)))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(store.coins) coins")
                ShopCloseButton(action: onClose)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ShopTabs(category: $category)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

            ShopHairline()

            VStack(spacing: 0) {
                ForEach(ShopCatalog.items(in: category)) { item in
                    ShopRow(item: item, store: store)
                    if item != ShopCatalog.items(in: category).last {
                        ShopHairline().padding(.leading, 56)
                    }
                }
            }
            .padding(.vertical, 4)

            ShopHairline()

            Text("Coins come from tasks done once the jar is full, finished weekly goals and sealed months.")
                .font(.system(size: 10.5))
                .foregroundStyle(GrainUI.ink.opacity(0.42))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .frame(width: Self.width)
        .background { ShopSurface(cornerRadius: 14) }
        .animation(.snappy(duration: 0.22), value: category)
        .animation(.snappy(duration: 0.22), value: store.coins)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Shop")
    }
}

/// One item: swatch, name and a short line, then its state on the right.
private struct ShopRow: View {
    let item: ShopItem
    let store: GoalStore

    var body: some View {
        HStack(spacing: 12) {
            ShopSwatch(colors: item.swatch)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 13))
                    .foregroundStyle(GrainUI.ink.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(item.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(GrainUI.ink.opacity(0.48))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            action
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var action: some View {
        if store.isEquipped(item.id) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                Text("Equipped")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
            }
            .foregroundStyle(ShopTone.forest.opacity(0.85))
            .frame(minWidth: 64, alignment: .trailing)
            .accessibilityLabel("\(item.name), equipped")
        } else if store.owns(item.id) {
            Button { store.equipItem(item.id) } label: {
                Text("Equip")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(ShopTone.walnut)
            }
            .buttonStyle(ShopPressStyle())
            .help("Use \(item.name)")
        } else {
            let affordable = store.canAfford(item.id)
            Button { store.purchaseItem(item.id) } label: {
                HStack(spacing: 4) {
                    CoinGlyph(size: 10)
                    Text("\(item.price)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(0.8))
                }
            }
            .buttonStyle(ShopPressStyle())
            .disabled(!affordable)
            .opacity(affordable ? 1 : 0.45)
            .help(affordable ? "Buy \(item.name) for \(item.price) coins"
                             : "\(item.price - store.coins) more coins to buy \(item.name)")
            .accessibilityLabel("Buy \(item.name) for \(item.price) coins")
        }
    }
}

/// Small matte preview: one color fills it, two split it on the diagonal, four make quadrants.
private struct ShopSwatch: View {
    let colors: [UInt32]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let fills = colors.map(ShopTone.color)
            switch fills.count {
            case 0: break
            case 1: context.fill(Path(rect), with: .color(fills[0]))
            case 2, 3:
                context.fill(Path(rect), with: .color(fills[0]))
                var lower = Path()
                lower.move(to: CGPoint(x: 0, y: size.height))
                lower.addLine(to: CGPoint(x: size.width, y: size.height))
                lower.addLine(to: CGPoint(x: size.width, y: size.height * 0.35))
                lower.addLine(to: CGPoint(x: 0, y: size.height * 0.85))
                lower.closeSubpath()
                context.fill(lower, with: .color(fills[1]))
            default:
                let w = size.width / 2, h = size.height / 2
                for (index, fill) in fills.prefix(4).enumerated() {
                    context.fill(Path(CGRect(x: CGFloat(index % 2) * w, y: CGFloat(index / 2) * h, width: w, height: h)), with: .color(fill))
                }
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(shape)
        .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.12), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}

/// Text tabs with a thin underline, like the sidebar's.
private struct ShopTabs: View {
    @Binding var category: ShopCategory
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 16) {
            ForEach(ShopCategory.allCases) { item in
                let isSelected = category == item
                Button { category = item } label: {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(GrainUI.ink.opacity(isSelected ? 0.9 : 0.4))
                        .padding(.bottom, 5)
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Rectangle()
                                    .fill(GrainUI.ink.opacity(0.75))
                                    .frame(height: 1.5)
                                    .matchedGeometryEffect(id: "underline", in: underline)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// Quiet tactile press: a faint well behind the label on hover, sinking a touch while pressed.
private struct ShopPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }

    private struct PressBody: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(GrainUI.ink.opacity(configuration.isPressed ? 0.11 : (isHovering && isEnabled ? 0.06 : 0.035)))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(GrainUI.ink.opacity(0.09), lineWidth: 0.5)
                }
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .offset(y: configuration.isPressed ? 0.5 : 0)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: isHovering)
                .contentShape(Rectangle())
                .onHover { isHovering = $0 }
        }
    }
}

private struct ShopCloseButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(GrainUI.ink.opacity(isHovering ? 0.75 : 0.45))
                .frame(width: 22, height: 22)
                .background(Circle().fill(GrainUI.ink.opacity(isHovering ? 0.07 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Close (Esc)")
        .accessibilityLabel("Close shop")
    }
}

private struct ShopSurface: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(.ultraThinMaterial)
            .overlay { shape.fill(GrainUI.cream.opacity(0.62)) }
            .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}

private struct ShopHairline: View {
    var body: some View {
        Rectangle()
            .fill(GrainUI.ink.opacity(0.10))
            .frame(height: 0.5)
    }
}

/// Earthy accents for the shop.
private enum ShopTone {
    static let forest = Color(red: 0.24, green: 0.36, blue: 0.27)
    static let walnut = Color(red: 0.40, green: 0.27, blue: 0.19)

    nonisolated static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}

/// Hosts the shop drawer beside the goals sidebar. It lies behind the sidebar and is clipped at the sidebar's right
/// edge (this layer's leading edge), so the drawer slides out from under that edge and never covers the goals list.
/// Only the leading side clips; the drawer's shadow still shows above, below and to the right.
struct ShopDrawerLayer: View {
    let store: GoalStore
    @Binding var isOpen: Bool

    /// Space between the sidebar and the open drawer.
    static let gap: CGFloat = 10

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isOpen {
                ShopDrawerView(store: store) { isOpen = false }
                    .padding(.leading, Self.gap)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mask(alignment: .topLeading) {
            Rectangle().padding(.vertical, -60).padding(.trailing, -60)
        }
        .environment(\.colorScheme, .light)
        .animation(.snappy(duration: 0.26), value: isOpen)
    }
}
