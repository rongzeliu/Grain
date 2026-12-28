//
//  MonthInspectorView.swift
//  Grain
//

import SwiftUI

/// Frosted panel for an archived month picked on the shelf: title, total, its tasks by pillar in one segmented bar,
/// and the completed goals, each listed once with how many times it was done. All of it from the month's sealed
/// snapshot.
struct MonthInspectorView: View {
    let month: ArchivedMonth
    let onClose: () -> Void

    /// The grouped row whose dates are showing, if any.
    @State private var expanded: TaskGroup.ID?

    static let width: CGFloat = 280

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(month.fullTitle)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(GrainUI.ink.opacity(0.9))
                    Text(month.total == 1 ? "1 task done" : "\(month.total) tasks done")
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

            CategoryBar(counts: month.pillarCounts)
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
                        ForEach(TaskGroup.groups(of: month.entries)) { group in
                            TaskGroupRow(group: group, isExpanded: expanded == group.id) {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    expanded = expanded == group.id ? nil : group.id
                                }
                            }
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

/// One bar for a month's tasks by pillar: a single rounded track split into each pillar's share, in the pillars'
/// colors with hairline gaps between them, and beneath it a compact legend of the pillars present with their
/// percentages (rounded so they always add up to 100). With nothing logged it's just the quiet empty track.
/// Reads only the counts it's given, so a sealed jar shows its frozen snapshot.
struct CategoryBar: View {
    let counts: [Pillar: Int]

    static let height: CGFloat = 8
    /// The gap between two segments.
    static let divider: CGFloat = 1.5

    /// The pillars with tasks, in the usual order, with their counts and whole-number percentages.
    private var shares: [(pillar: Pillar, count: Int, percent: Int)] {
        let present = Pillar.allCases.compactMap { pillar in counts[pillar].flatMap { $0 > 0 ? (pillar, $0) : nil } }
        let total = present.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return [] }
        // Largest remainder: floor every share, then hand the missing points to the biggest fractions.
        let exact = present.map { Double($0.1) * 100 / Double(total) }
        var percents = exact.map { Int($0.rounded(.down)) }
        let order = exact.indices.sorted { (exact[$0] - Double(percents[$0])) > (exact[$1] - Double(percents[$1])) }
        for index in order.prefix(100 - percents.reduce(0, +)) { percents[index] += 1 }
        return present.indices.map { (present[$0].0, present[$0].1, percents[$0]) }
    }

    var body: some View {
        let shares = shares
        let total = shares.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { proxy in
                let gaps = CGFloat(max(shares.count - 1, 0)) * Self.divider
                let width = max(proxy.size.width - gaps, 0)
                ZStack(alignment: .leading) {
                    // The track: all that shows when nothing's logged, and the hairlines between segments.
                    Capsule().fill(GrainUI.ink.opacity(0.08))
                    HStack(spacing: Self.divider) {
                        ForEach(shares, id: \.pillar) { share in
                            Rectangle()
                                .fill(share.pillar.color)
                                .frame(width: width * CGFloat(share.count) / CGFloat(max(total, 1)))
                        }
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: Self.height)
            .accessibilityHidden(true)

            if !shares.isEmpty {
                // Two to a row, so four pillars still sit tidily in the panel.
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                    ForEach(Array(stride(from: 0, to: shares.count, by: 2)), id: \.self) { row in
                        GridRow {
                            ForEach(shares[row..<min(row + 2, shares.count)], id: \.pillar) { share in
                                LegendItem(pillar: share.pillar, percent: share.percent)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shares.isEmpty ? "No tasks by pillar yet"
                            : shares.map { "\($0.pillar.title) \($0.percent) percent" }.joined(separator: ", "))
    }

    private struct LegendItem: View {
        let pillar: Pillar
        let percent: Int

        var body: some View {
            HStack(spacing: 6) {
                Circle().fill(pillar.color).frame(width: 7, height: 7)
                Text(pillar.title)
                    .font(.system(size: 12))
                    .foregroundStyle(GrainUI.ink.opacity(0.78))
                Text("\(percent)%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(GrainUI.ink.opacity(0.5))
            }
        }
    }
}

/// Every completion of one task in a month: the same name in the same pillar.
struct TaskGroup: Identifiable, Equatable {
    struct ID: Hashable {
        let title: String
        let pillar: Pillar
    }

    let id: ID
    /// When it was done, oldest first.
    let dates: [Date]

    var title: String { id.title }
    var pillar: Pillar { id.pillar }
    var count: Int { dates.count }

    /// The entries folded into one group per task, most done first, then by name.
    static func groups(of entries: [CompletedLogEntry]) -> [TaskGroup] {
        var dates: [ID: [Date]] = [:]
        for entry in entries {
            let title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            dates[ID(title: title, pillar: entry.pillar), default: []].append(entry.completedAt)
        }
        return dates.map { TaskGroup(id: $0.key, dates: $0.value.sorted()) }
            .sorted { a, b in
                if a.count != b.count { return a.count > b.count }
                let byName = a.title.localizedStandardCompare(b.title)
                if byName != .orderedSame { return byName == .orderedAscending }
                return Pillar.allCases.firstIndex(of: a.pillar)! < Pillar.allCases.firstIndex(of: b.pillar)!
            }
    }
}

/// One task with its pillar dot and a quiet count; clicking it shows the days it was done.
private struct TaskGroupRow: View {
    let group: TaskGroup
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var isHovering = false

    /// "Dec 2, 6, 10": the month named once, and again only where it changes.
    private var dayList: String {
        let calendar = Calendar.current
        var previous: Date?
        return group.dates.map { date in
            defer { previous = date }
            if let previous, calendar.isDate(previous, equalTo: date, toGranularity: .month) {
                return date.formatted(.dateTime.day())
            }
            return date.formatted(.dateTime.month(.abbreviated).day())
        }.joined(separator: ", ")
    }

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    Circle().fill(group.pillar.color).frame(width: 6, height: 6)
                    Text(group.title)
                        .font(.system(size: 12))
                        .foregroundStyle(GrainUI.ink.opacity(0.82))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(group.count)×")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(0.45))
                }
                if isExpanded {
                    Text(dayList)
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 15)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(GrainUI.ink.opacity(isHovering ? 0.04 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(group.title), \(group.pillar.title), done \(group.count) \(group.count == 1 ? "time" : "times")")
        .accessibilityHint(isExpanded ? "Hides the days" : "Shows the days")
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
