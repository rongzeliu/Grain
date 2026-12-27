//
//  MonthInspectorView.swift
//  Grain
//

import SwiftUI

/// Frosted panel for an archived month picked on the shelf: title, total, a four-pillar breakdown, and the
/// completed goals in order.
struct MonthInspectorView: View {
    let month: ArchivedMonth
    let onClose: () -> Void

    static let width: CGFloat = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(month.fullTitle)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(GrainUI.ink.opacity(0.9))
                    Text(month.entries.count == 1 ? "1 goal completed" : "\(month.entries.count) goals completed")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(0.5))
                }
                Spacer()
                CloseButton(action: onClose)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            InspectorHairline()

            PillarBreakdown(counts: month.pillarCounts, total: month.entries.count)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            InspectorHairline()

            if month.entries.isEmpty {
                Text("Nothing was logged this month.")
                    .font(.system(size: 12))
                    .foregroundStyle(GrainUI.ink.opacity(0.45))
                    .padding(16)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(month.entries.sorted { $0.completedAt < $1.completedAt }) { entry in
                            EntryRow(entry: entry)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.automatic)
                .frame(maxHeight: 300)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: Self.width)
        .background { FrostedPanel(cornerRadius: 14) }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(month.fullTitle)
    }
}

/// Four rows, always in the same order: dot, name, a thin proportion line, count.
private struct PillarBreakdown: View {
    let counts: [Pillar: Int]
    let total: Int

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
            ForEach(Pillar.allCases) { pillar in
                let count = counts[pillar, default: 0]
                GridRow {
                    HStack(spacing: 7) {
                        Circle().fill(pillar.color).frame(width: 7, height: 7)
                        Text(pillar.title)
                            .font(.system(size: 12))
                            .foregroundStyle(GrainUI.ink.opacity(count > 0 ? 0.8 : 0.4))
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(GrainUI.ink.opacity(0.08))
                            Capsule()
                                .fill(pillar.color)
                                .frame(width: total > 0 ? proxy.size.width * CGFloat(count) / CGFloat(total) : 0)
                        }
                    }
                    .frame(height: 3)
                    .gridColumnAlignment(.leading)
                    Text("\(count)")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(count > 0 ? 0.6 : 0.3))
                        .gridColumnAlignment(.trailing)
                }
            }
        }
    }
}

private struct EntryRow: View {
    let entry: CompletedLogEntry

    var body: some View {
        HStack(spacing: 9) {
            Circle().fill(entry.pillar.color).frame(width: 6, height: 6)
            Text(entry.title)
                .font(.system(size: 12))
                .foregroundStyle(GrainUI.ink.opacity(0.82))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(entry.completedAt, format: .dateTime.month(.abbreviated).day())
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(GrainUI.ink.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

private struct CloseButton: View {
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
        .accessibilityLabel("Close")
    }
}

/// Warm-tinted frosted surface with a hairline edge, matching the goals sidebar.
private struct FrostedPanel: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(.ultraThinMaterial)
            .overlay { shape.fill(GrainUI.cream.opacity(0.62)) }
            .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}

private struct InspectorHairline: View {
    var body: some View {
        Rectangle()
            .fill(GrainUI.ink.opacity(0.10))
            .frame(height: 0.5)
    }
}
