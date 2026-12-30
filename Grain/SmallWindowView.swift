//
//  SmallWindowView.swift
//  Grain
//

import SwiftUI

/// What the small window shows over the jar: one strip with the next goal to do, and today's list above it on demand.
struct SmallWindowView: View {
    let store: GoalStore
    @Binding var showsList: Bool
    /// The controls step out of the way until the pointer moves; the strip stays.
    let isResting: Bool
    let onExpand: () -> Void
    let onSeal: () -> Void
    let onAddGoal: () -> Void

    /// The goal just checked off here stays a moment, crossed out, so a misclick can be taken back.
    @State private var justChecked: TodayGoal.ID?
    @State private var listHeight: CGFloat = 0

    private static let checkedLinger: Duration = .seconds(1.4)

    private var goals: [TodayGoal] {
        store.weeklyInToday.map { .init(id: .weekly($0.id), title: $0.title, pillar: $0.pillar, isDone: store.isCheckedToday($0)) }
            + store.daily.map { .init(id: .daily($0.id), title: $0.title, pillar: $0.pillar, isDone: $0.isCompleted) }
    }

    var body: some View {
        let goals = goals
        let current = goals.first { $0.id == justChecked } ?? goals.first { !$0.isDone }
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if let notice { noticePill(notice) }
                Spacer(minLength: 0)
                expandButton.opacity(isResting ? 0 : 1)
            }
            Spacer(minLength: 0)
            VStack(spacing: 8) {
                if showsList {
                    list.transition(.opacity.combined(with: .offset(y: 6)))
                }
                strip(goals, current: current)
            }
            .background { if showsList { OutsideClickReader { showsList = false } } }
        }
        .padding(10)
        .background {
            if showsList {
                Button("") { showsList = false }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
        }
        .environment(\.colorScheme, .light)
        // Grain is usually behind another app here: the first click already checks a goal off.
        .allowsWindowActivationEvents(true)
        .animation(.easeOut(duration: 0.18), value: showsList)
        .animation(.snappy(duration: 0.28), value: current?.id)
        .onChange(of: goals.isEmpty || store.needsMonthSeal) { _, noList in if noList { showsList = false } }
        .task(id: justChecked) {
            guard justChecked != nil else { return }
            do { try await Task.sleep(for: Self.checkedLinger) } catch { return }
            justChecked = nil
        }
    }

    private var expandButton: some View {
        Button(action: onExpand) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GrainUI.ink.opacity(0.75))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { SidebarSurface(cornerRadius: 9) }
        .help("Full window (⇧⌘M)")
        .accessibilityLabel("Full window")
    }

    // MARK: - Strip

    private func strip(_ goals: [TodayGoal], current: TodayGoal?) -> some View {
        HStack(spacing: 10) {
            if store.needsMonthSeal {
                // Checking a goal off now would put the old jar away without its ceremony, so sealing comes first.
                Text("Seal \(store.activeMonthName) to start fresh")
                    .font(.system(size: 13))
                    .foregroundStyle(GrainUI.ink.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextLink(title: "Seal", size: 13, action: onSeal)
                    .padding(.trailing, 6)
            } else if let current {
                goalButton(current)
                    .id(current.id)
                    .transition(.opacity)
            } else if goals.isEmpty {
                TextLink(title: "+ Add a goal", size: 13, action: onAddGoal)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("All done today")
                    .font(.system(size: 13))
                    .foregroundStyle(GrainUI.ink.opacity(0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }
            if !goals.isEmpty, !store.needsMonthSeal { countButton(goals) }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 40)
        .background { SidebarSurface(cornerRadius: 12) }
    }

    /// A new month to look over, which needs the whole desk.
    private var notice: String? {
        if store.needsGoalReview { return "A fresh jar for \(store.activeMonthName)" }
        return nil
    }

    /// Up beside the expand button, clear of the jar and the goals.
    private func noticePill(_ text: String) -> some View {
        HStack(spacing: 8) {
            Text(text).lineLimit(1)
            TextLink(title: "Open", size: 11.5, action: onExpand)
        }
        .font(.system(size: 11.5))
        .foregroundStyle(GrainUI.ink.opacity(0.7))
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background { SidebarSurface(cornerRadius: 9) }
    }

    private func goalButton(_ goal: TodayGoal) -> some View {
        Button { toggle(goal) } label: {
            HStack(spacing: 10) {
                Checkbox(isOn: goal.isDone, color: goal.pillar.color)
                Text(goal.title)
                    .font(.system(size: 13))
                    .foregroundStyle(GrainUI.ink.opacity(goal.isDone ? 0.42 : 0.88))
                    .strikethrough(goal.isDone, color: GrainUI.ink.opacity(0.35))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(goal.title)
        .accessibilityValue(goal.isDone ? "Done" : "Not done")
    }

    private func countButton(_ goals: [TodayGoal]) -> some View {
        Button { showsList.toggle() } label: {
            HStack(spacing: 4) {
                Text("\(goals.filter(\.isDone).count) of \(goals.count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Image(systemName: "chevron.up")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(showsList ? 180 : 0))
            }
            .foregroundStyle(GrainUI.ink.opacity(0.55))
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .background { CoinTargetReporter() }  // overflow coins land here while the counter is hidden
        .help(showsList ? "Close the list" : "Show all of today's goals")
    }

    private func toggle(_ goal: TodayGoal) {
        justChecked = goal.isDone ? nil : goal.id
        switch goal.id {
        case .weekly(let id): store.toggleInToday(id)
        case .daily(let id): store.toggleDaily(id)
        }
    }

    // MARK: - List

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(store.weeklyInToday) { goal in
                    ScheduledRow(goal: goal, store: store)
                    SidebarHairline().padding(.leading, 14)
                }
                ForEach(store.daily) { goal in
                    DailyRow(goal: goal, store: store, canDelete: false)
                    SidebarHairline().padding(.leading, 14)
                }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { listHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: listHeight)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background { SidebarSurface(cornerRadius: 12) }
    }
}

/// A row of Today, whichever kind of goal it comes from.
private struct TodayGoal: Identifiable {
    enum ID: Hashable {
        case weekly(WeeklyGoal.ID), daily(DailyGoal.ID)
    }

    let id: ID
    let title: String
    let pillar: Pillar
    let isDone: Bool
}
