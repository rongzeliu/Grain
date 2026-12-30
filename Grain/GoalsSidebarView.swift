//
//  GoalsSidebarView.swift
//  Grain
//

import AppKit
import SwiftUI

/// Collapsible frosted goals panel on the left edge, with Today (checklist) and Week (frequency targets) tabs.
struct GoalsSidebarView: View {
    let store: GoalStore
    @AppStorage("sidebar.collapsed") private var isCollapsed = false
    @AppStorage("sidebar.tab") private var tab: SidebarTab = .today
    /// The shop drawer's state; the drawer itself is mounted by the parent, behind this panel's right edge.
    @Binding var showsShop: Bool
    @Environment(\.undoManager) private var undoManager
    @State private var listHeight: CGFloat = 0

    static let width: CGFloat = 272

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isCollapsed {
                Button { isCollapsed = false } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GrainUI.ink.opacity(0.75))
                        .frame(width: 32, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background { SidebarSurface(cornerRadius: 10) }
                .background { CoinTargetReporter() }  // coins land here while the panel is hidden
                .help("Show goals (⌘\\)")
                .transition(.opacity)
            } else {
                panel
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .background {
            // One shortcut for both states.
            Button("") { isCollapsed.toggle() }
                .keyboardShortcut("\\", modifiers: .command)
                .hidden()
            // ⌘Z normally reaches the delete through Edit › Undo (the store registers it with the window's undo
            // manager); this backup only exists while an undo is pending and no text is being edited, so it
            // never takes ⌘Z away from a text field.
            if showsShop, !isCollapsed {
                Button("") { showsShop = false }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
            if store.lastDeleted != nil, !store.isEditingText {
                Button("") { store.undoLastDelete() }
                    .keyboardShortcut("z", modifiers: .command)
                    .hidden()
            }
        }
        .onAppear { store.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in store.undoManager = manager }
        .environment(\.colorScheme, .light)  // a light, warm material regardless of the system appearance
        .onChange(of: isCollapsed) { _, collapsed in if collapsed { showsShop = false } }
        .animation(.snappy(duration: 0.28), value: isCollapsed)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                TabSwitch(tab: $tab)
                Spacer()
                CoinCounter(coins: store.coins, event: store.coinEvent, isShopOpen: showsShop) { showsShop.toggle() }
                    .spotlightAnchor(.coins)  // the onboarding tour's coins stop
                Text(summary)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(GrainUI.ink.opacity(0.45))
                    .contentTransition(.numericText())
                Button { isCollapsed = true } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GrainUI.ink.opacity(0.55))
                        .frame(width: 22, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Hide goals (⌘\\)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            SidebarHairline()

            // Sized to its rows until it runs out of room, then it scrolls. (One scroll view throughout: swapping
            // between a plain and a scrolling list would reset a half-typed goal when the vagueness hint grows the row.)
            ScrollView {
                list.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { listHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: listHeight)

            if let deleted = store.lastDeleted {
                UndoStrip(title: deleted.title) { store.undoLastDelete() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(width: Self.width)
        .background { SidebarSurface(cornerRadius: 14) }
        .animation(.snappy(duration: 0.25), value: tab)
        .animation(.snappy(duration: 0.25), value: store.lastDeleted)
    }

    @ViewBuilder
    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch tab {
            case .today:
                // Weekly goals scheduled for today first (the routine), then one-off tasks and wins.
                ForEach(store.weeklyInToday) { goal in
                    ScheduledRow(goal: goal, store: store)
                    SidebarHairline().padding(.leading, 14)
                }
                ForEach(store.daily) { goal in
                    DailyRow(goal: goal, store: store)
                    SidebarHairline().padding(.leading, 14)
                }
                AddGoalRow(store: store, kind: .today) { draft in
                    store.addDaily(title: draft.title, pillar: draft.pillar, completed: draft.completed)
                }
            case .week:
                ForEach(store.weekly) { goal in
                    WeeklyRow(goal: goal, store: store)
                    SidebarHairline().padding(.leading, 14)
                }
                AddGoalRow(store: store, kind: .week) { draft in
                    store.addWeekly(title: draft.title, pillar: draft.pillar, target: draft.target, scheduledDays: draft.days)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var summary: String {
        switch tab {
        case .today:
            let scheduled = store.weeklyInToday
            let total = scheduled.count + store.daily.count
            let done = scheduled.filter(store.isCheckedToday).count + store.daily.filter(\.isCompleted).count
            return total == 0 ? "" : "\(done) of \(total)"
        case .week:
            return store.weekly.isEmpty ? "" : "\(store.weekly.filter { $0.completedCount >= $0.targetCount }.count) of \(store.weekly.count)"
        }
    }
}

enum SidebarTab: String, CaseIterable {
    case today, week

    var title: String {
        switch self {
        case .today: "Today"
        case .week: "Week"
        }
    }
}

// MARK: - Chrome

/// Quiet strip at the foot of the panel after a delete: `Deleted "Title" · Undo`.
private struct UndoStrip: View {
    let title: String
    let undo: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            SidebarHairline()
            HStack(spacing: 5) {
                Text("Deleted \u{201C}\(title)\u{201D}")
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(GrainUI.ink.opacity(0.5))
                Text("·").foregroundStyle(GrainUI.ink.opacity(0.3))
                Button(action: undo) {
                    Text("Undo")
                        .fontWeight(.medium)
                        .underline(true, color: GrainUI.ink.opacity(isHovering ? 0.6 : 0.3))
                        .foregroundStyle(GrainUI.ink.opacity(isHovering ? 0.95 : 0.75))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHovering = $0 }
                .help("Undo delete (⌘Z)")
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(GrainUI.sand.opacity(0.35))  // a touch warmer than the panel
        }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

/// Warm-tinted translucent surface with a hairline edge.
struct SidebarSurface: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(.ultraThinMaterial)
            .overlay { shape.fill(GrainUI.cream.opacity(0.62)) }
            .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}

struct SidebarHairline: View {
    var body: some View {
        Rectangle()
            .fill(GrainUI.ink.opacity(0.10))
            .frame(height: 0.5)
    }
}

/// Text tabs with a thin underline under the selected one.
private struct TabSwitch: View {
    @Binding var tab: SidebarTab
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 16) {
            ForEach(SidebarTab.allCases, id: \.self) { item in
                let isSelected = tab == item
                Button { tab = item } label: {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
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
            }
        }
    }
}

struct PillarDot: View {
    let pillar: Pillar
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(pillar.color)
            .frame(width: size, height: size)
            .help(pillar.title)
    }
}

/// Faint highlight under the pointer, for a tactile feel without borders or cards.
private struct RowHover: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background(GrainUI.ink.opacity(isHovering ? 0.035 : 0))
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

// MARK: - Today

struct DailyRow: View {
    let goal: DailyGoal
    let store: GoalStore
    /// Off in the small window, which has no undo strip.
    var canDelete = true
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Checkbox(isOn: goal.isCompleted, color: goal.pillar.color)
            Text(goal.title)
                .font(.system(size: 13))
                .foregroundStyle(GrainUI.ink.opacity(goal.isCompleted ? 0.42 : 0.88))
                .strikethrough(goal.isCompleted, color: GrainUI.ink.opacity(0.35))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if canDelete { DeleteButton(isVisible: isHovering) { store.deleteDaily(goal.id) } }
            PillarDot(pillar: goal.pillar)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture { store.toggleDaily(goal.id) }
        .background(GrainUI.ink.opacity(isHovering ? 0.035 : 0))
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .contextMenu {
            if canDelete { Button("Delete Goal", role: .destructive) { store.deleteDaily(goal.id) } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(goal.isCompleted ? "Done" : "Not done")
        .accessibilityAction { store.toggleDaily(goal.id) }
    }
}

/// A weekly goal surfaced in Today. Checking it drops one keepsake and counts the session toward the week; it's
/// managed (renamed, rescheduled, deleted) on the Week tab, so it has no delete here.
struct ScheduledRow: View {
    let goal: WeeklyGoal
    let store: GoalStore
    @State private var isHovering = false

    var body: some View {
        let isChecked = store.isCheckedToday(goal)
        HStack(spacing: 10) {
            Checkbox(isOn: isChecked, color: goal.pillar.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.title)
                    .font(.system(size: 13))
                    .foregroundStyle(GrainUI.ink.opacity(isChecked ? 0.42 : 0.88))
                    .strikethrough(isChecked, color: GrainUI.ink.opacity(0.35))
                    .lineLimit(2)
                WeeklySubtitle(goal: goal, nudge: store.runwayNudge(for: goal), showsProgress: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PillarDot(pillar: goal.pillar)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture { store.toggleInToday(goal.id) }
        .background(GrainUI.ink.opacity(isHovering ? 0.035 : 0))
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.snappy(duration: 0.2), value: goal.completedCount)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isChecked ? "Done" : "Not done")
        .accessibilityAction { store.toggleInToday(goal.id) }
    }
}

/// One quiet line under a weekly goal: its schedule ("M W F", or "Any day"), then either the week's progress or,
/// when the remaining days only just cover the sessions left, a warm terracotta runway nudge.
private struct WeeklySubtitle: View {
    let goal: WeeklyGoal
    let nudge: String?
    /// The Week tab shows the count on the right already, so its subtitle leaves it out.
    let showsProgress: Bool

    var body: some View {
        let schedule = Weekdays.caption(for: goal.scheduledDays) ?? "Any day"
        let line: Text = if let nudge {
            Text("\(schedule)  ·  \(Text(nudge).foregroundStyle(GrainUI.terracotta.opacity(0.95)))")
        } else if showsProgress {
            Text("\(schedule)  ·  \(goal.completedCount)/\(goal.targetCount) this week")
        } else {
            Text(schedule)
        }
        return line
            .foregroundStyle(GrainUI.ink.opacity(0.38))
            .font(.system(size: 10, weight: .medium))
            .lineLimit(1)
            .contentTransition(.numericText())
    }
}

/// Quiet × that appears only while the row is hovered.
private struct DeleteButton: View {
    let isVisible: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(GrainUI.ink.opacity(isHovering ? 0.7 : 0.35))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .help("Delete goal")
        .accessibilityLabel("Delete goal")
    }
}

struct Checkbox: View {
    let isOn: Bool
    let color: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        ZStack {
            shape.strokeBorder(GrainUI.ink.opacity(isOn ? 0 : 0.32), lineWidth: 1)
            if isOn {
                shape.fill(color)
                Image(systemName: "checkmark")
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundStyle(GrainUI.cream)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .frame(width: 15, height: 15)
        .animation(.snappy(duration: 0.18), value: isOn)
    }
}

// MARK: - Week

/// Click the title to rename the goal: Return or a click elsewhere saves, Escape puts the old title back.
private struct WeeklyRow: View {
    let goal: WeeklyGoal
    let store: GoalStore
    @State private var isHovering = false
    @State private var isRenaming = false
    @State private var newTitle = ""
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        if isRenaming {
                            titleField
                        } else {
                            // Crossed out once the week's target is met, like a checked Today task.
                            Text(goal.title)
                                .font(.system(size: 13))
                                .foregroundStyle(GrainUI.ink.opacity(isDone ? 0.42 : 0.88))
                                .strikethrough(isDone, color: GrainUI.ink.opacity(0.35))
                                .lineLimit(1)
                                .contentShape(Rectangle())
                                .onTapGesture(perform: startRenaming)
                                .help("\(goal.title)\nClick to rename")
                                .accessibilityAction(named: "Rename", startRenaming)
                        }
                        PillarDot(pillar: goal.pillar)
                            .opacity(isDone ? 0.6 : 1)
                    }
                    WeeklySubtitle(goal: goal, nudge: store.runwayNudge(for: goal), showsProgress: false)
                }
                Spacer(minLength: 6)
                DeleteButton(isVisible: isHovering) { store.deleteWeekly(goal.id) }
                Text("\(goal.completedCount)/\(goal.targetCount)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(GrainUI.ink.opacity(0.5))
                    .contentTransition(.numericText())
            }
            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    ForEach(0..<goal.targetCount, id: \.self) { index in
                        Capsule()
                            .fill(index < goal.completedCount ? goal.pillar.color : GrainUI.ink.opacity(0.12))
                            .frame(height: 3)
                    }
                }
                .frame(maxWidth: .infinity)
                StepButton(systemImage: "minus", help: "Undo last logged session") { store.undoSession(goal.id) }
                    .disabled(goal.manualCount == 0)  // sessions from checked Today goals are undone by unchecking them
                StepButton(systemImage: "plus", help: "Log a session") { store.logSession(goal.id) }
                    .disabled(goal.completedCount >= goal.targetCount)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(GrainUI.ink.opacity(isHovering ? 0.035 : 0))
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.snappy(duration: 0.2), value: goal.completedCount)
        .onChange(of: isTitleFocused) { _, focused in
            store.isEditingText = focused
            if !focused { finishRenaming() }
        }
        .onDisappear {
            guard isRenaming else { return }
            finishRenaming()
            store.isEditingText = false
        }
        .contextMenu {
            Button("Rename", action: startRenaming)
            // A new target counts from now: what's done this week stays done (4/3 reads as over target), its
            // charms stay in the jar, and the change itself earns nothing.
            Menu("Times per Week") {
                ForEach(Array(GoalStore.targetRange), id: \.self) { count in
                    Toggle("\(count)× a week", isOn: Binding(
                        get: { goal.targetCount == count },
                        set: { _ in store.setTarget(goal.id, to: count) }))
                }
            }
            Divider()
            Button("Delete Goal", role: .destructive) { store.deleteWeekly(goal.id) }
        }
    }

    private var isDone: Bool { goal.completedCount >= goal.targetCount }

    private var titleField: some View {
        TextField("Weekly goal", text: $newTitle)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(GrainUI.ink)
            .focused($isTitleFocused)
            .onSubmit(finishRenaming)
            .onExitCommand {
                newTitle = goal.title
                finishRenaming()
            }
            .background { OutsideClickReader(onClick: finishRenaming) }
    }

    private func startRenaming() {
        newTitle = goal.title
        isRenaming = true
        isTitleFocused = true
    }

    /// Safe to call twice (Return also moves the focus away). A blank title keeps the old one.
    private func finishRenaming() {
        guard isRenaming else { return }
        isRenaming = false
        isTitleFocused = false
        store.renameWeekly(goal.id, to: newTitle)
    }
}

private struct StepButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(GrainUI.ink.opacity(isEnabled ? 0.6 : 0.2))
                .frame(width: 20, height: 18)
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(GrainUI.ink.opacity(isHovering && isEnabled ? 0.07 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help)
    }
}

// MARK: - Add goal

struct GoalDraft {
    var title: String
    var pillar: Pillar
    /// Week only: days it appears in Today (empty = a flexible counter).
    var days: Set<Int>
    var target: Int
    /// Added already checked (⇧↩ in Today): a spontaneous win logged in one step.
    var completed: Bool
}

/// "+ Quick add" that opens in place: a title field and the 2×2 pillar grid, plus (Week) a target and the days it
/// shows up in Today. "Break down a goal" sits beside it, and a vague title gets a quiet hint that leads there too. Enter adds and stays open for the next one; ⇧Enter in Today adds it already done;
/// Escape or × closes it; a click anywhere else tucks it away, keeping what was typed for the next time it opens.
private struct AddGoalRow: View {
    enum Kind { case today, week }

    let store: GoalStore
    let kind: Kind
    let onAdd: (GoalDraft) -> Void

    @State private var isAdding = false
    @State private var title = ""
    @State private var pillar: Pillar = .projects
    @State private var days: Set<Int> = []
    @State private var target = 3
    /// The pillar was chosen by hand, so picking a reword leaves it alone.
    @State private var pickedPillar = false
    @State private var breakdown: GoalMoldView.Request?
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isAdding {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        TextField(kind == .week ? "Weekly goal" : "New goal", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(GrainUI.ink)
                            .focused($isFocused)
                            .onKeyPress(.return, phases: .down) { press in
                                guard kind == .today, press.modifiers.contains(.shift) else { return .ignored }
                                commit(completed: true)
                                return .handled
                            }
                            .onSubmit {
                                // Fallback in case the field editor turns ⇧↩ into a plain submit before onKeyPress sees it.
                                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                                commit(completed: kind == .today && shift)
                            }
                            .onExitCommand(perform: close)
                        DismissButton(action: close)
                    }
                    VagueGoalNudge(text: title) { reword, suggested in
                        title = reword
                        if let suggested, !pickedPillar { pillar = suggested }
                        isFocused = true
                    } onBreakDown: { key in
                        breakdown = .init(text: title, moldKey: key, pillar: pillar)
                    }
                    PillarPicker(selection: Binding(get: { pillar }, set: { pillar = $0; pickedPillar = true }))
                    switch kind {
                    case .today:
                        Text("↵ add  ·  ⇧↵ log as done")
                            .font(.system(size: 10))
                            .foregroundStyle(GrainUI.ink.opacity(0.32))
                    case .week:
                        HStack {
                            Text("Per week")
                                .font(.system(size: 11))
                                .foregroundStyle(GrainUI.ink.opacity(0.45))
                            Spacer(minLength: 4)
                            WeeklyTargetStepper(target: $target)
                        }
                        HStack(spacing: 10) {
                            Text("Schedule")
                                .font(.system(size: 11))
                                .foregroundStyle(GrainUI.ink.opacity(0.45))
                            Spacer(minLength: 4)
                            DaysPicker(days: $days)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background { OutsideClickReader(onClick: tuckAway) }
                .transition(.opacity)
            } else {
                HStack(spacing: 0) {
                    QuickAddButton {
                        isAdding = true
                        isFocused = true
                    }
                    TextLink(title: "Break down a goal", size: 12) { breakdown = .init(pillar: pillar) }
                        .help("Turn something broad into a small weekly goal")
                        .padding(.trailing, 14)
                }
            }
        }
        .sheet(item: $breakdown) { request in
            GoalMoldView(request: request) { goal in
                store.add(goal)
                close()  // what was typed has become the new goal
            }
        }
        .onChange(of: isFocused) { _, focused in
            store.isEditingText = focused
            if !focused, title.trimmingCharacters(in: .whitespaces).isEmpty { isAdding = false }
        }
        .onDisappear { store.isEditingText = false }
        // The pillar follows the words ("Sketch a poster" is Creative) until one is chosen by hand.
        .onChange(of: title) { _, title in
            if !pickedPillar, let match = GoalMold.matching(title)?.category.pillar { pillar = match }
        }
        // Picking days suggests the target (M W F → 3× a week); it can still be adjusted afterwards.
        .onChange(of: days) { _, newDays in
            if !newDays.isEmpty { target = newDays.count }
        }
    }

    private func commit(completed: Bool) {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return close() }
        onAdd(GoalDraft(title: title, pillar: pillar, days: days, target: target, completed: completed))
        title = ""
        days = []  // a schedule is a deliberate choice per goal; the pillar carries over for quick entry
        pickedPillar = false
        isFocused = true
    }

    private func tuckAway() {
        isFocused = false
        isAdding = false
        store.isEditingText = false
    }

    private func close() {
        title = ""
        pickedPillar = false
        isFocused = false
        isAdding = false
    }
}

/// "+ Quick add": the ink darkens and the row warms a little under the pointer.
private struct QuickAddButton: View {
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Label("Quick add", systemImage: "plus")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GrainUI.ink.opacity(isHovering ? 0.85 : 0.5))
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(GrainUI.ink.opacity(isHovering ? 0.08 : 0))
                }
                .padding(.leading, 7)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DismissButton: View {
    var help = "Close (Esc)"
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(GrainUI.ink.opacity(isHovering ? 0.8 : 0.45))
                .frame(width: 20, height: 20)
                .background {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(GrainUI.ink.opacity(isHovering ? 0.08 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help(help)
        .accessibilityLabel("Close")
    }
}

/// Reports a click that starts outside this view: elsewhere in its window or, when it's in a sheet, on the window behind. The desk is a 3D scene that never takes the
/// keyboard, so clicking it wouldn't otherwise move focus out of a text field. The click still does its own job.
struct OutsideClickReader: NSViewRepresentable {
    let onClick: () -> Void

    func makeNSView(context: Context) -> Reader { Reader() }
    func updateNSView(_ view: Reader, context: Context) { view.onClick = onClick }
    static func dismantleNSView(_ view: Reader, coordinator: ()) { view.stop() }

    final class Reader: NSView {
        var onClick: () -> Void = {}
        private var monitor: Any?
        private var startedOutside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                guard let self else { return event }
                handle(event)
                // The window behind a sheet can't use the click, and would only beep.
                return event.window != nil && event.window === window?.sheetParent ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Acts on release, so nothing moves under a click that is still landing (and selecting text by dragging
        /// out of the field doesn't count).
        private func handle(_ event: NSEvent) {
            if event.type == .leftMouseDown {
                startedOutside = event.window === window
                    ? !bounds.contains(convert(event.locationInWindow, from: nil))
                    : event.window != nil && event.window === window?.sheetParent
            } else if startedOutside {
                startedOutside = false
                DispatchQueue.main.async { [weak self] in self?.onClick() }
            }
        }
    }
}

/// Any day | M T W T F S S — which days a weekly goal appears in Today. Any day (no days picked) means it
/// follows you in Today every day until the week's target is met. Plain text options; the choice is shown by
/// weight, opacity and a thin underline.
struct DaysPicker: View {
    @Binding var days: Set<Int>
    var size: CGFloat = 11

    var body: some View {
        let isAnyDay = days.isEmpty
        HStack(spacing: 8) {
            RepeatOption(title: "Any day", isSelected: isAnyDay, underlined: isAnyDay, size: size) {
                days = []
            }
            Rectangle()
                .fill(GrainUI.ink.opacity(0.15))
                .frame(width: 0.5, height: 11)
            HStack(spacing: 3) {
                ForEach(Weekdays.order, id: \.self) { weekday in
                    let included = days.contains(weekday)
                    RepeatOption(title: Weekdays.letter(for: weekday), isSelected: included,
                                 underlined: included, minWidth: size - 1, size: size) {
                        if included { days.remove(weekday) } else { days.insert(weekday) }
                    }
                    .accessibilityLabel(Calendar(identifier: .gregorian).weekdaySymbols[weekday - 1])
                }
            }
        }
        .fixedSize()  // never wrap "Any day" or the letters; the row gives up its spacer instead
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Schedule")
    }
}

private struct RepeatOption: View {
    let title: String
    let isSelected: Bool
    let underlined: Bool
    var minWidth: CGFloat = 0
    var size: CGFloat = 11
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .font(.system(size: size, weight: isSelected ? .medium : .regular))
                .foregroundStyle(GrainUI.ink.opacity(isSelected ? 0.9 : (isHovering ? 0.6 : 0.38)))
                .frame(minWidth: minWidth)
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(GrainUI.ink.opacity(underlined ? 0.6 : 0))
                        .frame(height: 1)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.snappy(duration: 0.15), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The four pillars as a 2×2 grid, each dot directly beside its own label so color and name never get mismatched.
private struct PillarPicker: View {
    @Binding var selection: Pillar

    private static let rows: [[Pillar]] = [[.projects, .fitness], [.academic, .creative]]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 2) {
            ForEach(Self.rows, id: \.self) { row in
                GridRow {
                    ForEach(row) { pillar in
                        PillarOption(pillar: pillar, isSelected: selection == pillar) { selection = pillar }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pillar")
    }
}

private struct PillarOption: View {
    let pillar: Pillar
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Circle()
                    .fill(pillar.color)
                    .frame(width: 8, height: 8)
                    .padding(2.5)
                    .overlay {
                        Circle().strokeBorder(GrainUI.ink.opacity(isSelected ? 0.5 : 0), lineWidth: 1)
                    }
                Text(pillar.title)
                    .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(GrainUI.ink)
            }
            .opacity(isSelected ? 1 : (isHovering ? 0.7 : 0.45))
            .padding(.vertical, 3)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())  // the dot, the label and the gap between them are all one target
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.snappy(duration: 0.18), value: isSelected)
        .accessibilityLabel(pillar.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct WeeklyTargetStepper: View {
    @Binding var target: Int

    var body: some View {
        HStack(spacing: 2) {
            StepButton(systemImage: "minus", help: "Fewer per week") { target -= 1 }
                .disabled(target <= GoalStore.targetRange.lowerBound)
            Text("\(target)× wk")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(GrainUI.ink.opacity(0.65))
                .frame(minWidth: 34)
            StepButton(systemImage: "plus", help: "More per week") { target += 1 }
                .disabled(target >= GoalStore.targetRange.upperBound)
        }
    }
}

/// Quiet coin count: a brass coin and tabular digits. Each award floats a brief "+1" (or "+5") up from it. Overflow
/// coins fly in from the jar (`CoinFlights`): until one lands it isn't counted, then the counter pulses.
private struct CoinCounter: View {
    let coins: Int
    let event: GoalStore.CoinEvent?
    /// The counter is the shop's button.
    let isShopOpen: Bool
    let toggleShop: () -> Void
    @State private var isHovering = false
    @Environment(CoinFlights.self) private var flights: CoinFlights?
    @State private var shown: Shown?
    @State private var risen = false
    /// Bumps on every increase: the counter dips as if it caught the coin's weight, bops up, and settles.
    @State private var catches = 0

    private struct Shown: Equatable {
        let id = UUID()
        let amount: Int
    }

    private var displayed: Int { max(0, coins - (flights?.pendingAmount ?? 0)) }

    var body: some View {
        HStack(spacing: 3) {
            CoinGlyph(size: 10)
            Text("\(displayed)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(GrainUI.ink.opacity(0.6))
                .contentTransition(.numericText(value: Double(displayed)))
        }
        .keyframeAnimator(initialValue: Catch(), trigger: catches) { content, value in
            content.scaleEffect(value.scale).offset(y: value.offset)
        } keyframes: { _ in
            KeyframeTrack(\.offset) {
                CubicKeyframe(3.5, duration: 0.08)   // dips under the weight
                CubicKeyframe(-4, duration: 0.14)    // bops up
                SpringKeyframe(0, duration: 0.42, spring: .init(duration: 0.42, bounce: 0.3))  // settles
            }
            KeyframeTrack(\.scale) {
                LinearKeyframe(1, duration: 0.08)
                CubicKeyframe(1.06, duration: 0.14)
                SpringKeyframe(1, duration: 0.42, spring: .init(duration: 0.42, bounce: 0.3))
            }
        }
        .overlay(alignment: .top) {
            if let shown {
                Text("+\(shown.amount)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(CoinGlyph.brass)
                    .offset(y: risen ? -16 : -4)
                    .opacity(risen ? 0 : 1)
                    .allowsHitTesting(false)
                    .id(shown.id)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(GrainUI.ink.opacity(isShopOpen ? 0.08 : (isHovering ? 0.05 : 0)))
        }
        .background { CoinTargetReporter() }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggleShop)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.snappy(duration: 0.3), value: displayed)
        .onChange(of: event) { _, new in
            guard let new else { return }
            // Overflow coins announce themselves when they land, not when they're awarded.
            if case .overflow = new.source, flights != nil { return }
            celebrate(new.amount)
        }
        .onChange(of: flights?.lastLanding) { _, landing in
            guard let landing else { return }
            celebrate(landing.amount)
        }
        .help(isShopOpen ? "Close the shop" : "\(displayed == 1 ? "1 coin" : "\(displayed) coins") · Open the shop")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(displayed == 1 ? "1 coin" : "\(displayed) coins")
        .accessibilityHint("Opens the shop")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggleShop() }
    }

    private struct Catch {
        var offset: CGFloat = 0
        var scale: CGFloat = 1
    }

    /// The "+N" fade-up and the catch-and-bop, for a landed coin or a bonus.
    private func celebrate(_ amount: Int) {
        catches += 1
        let next = Shown(amount: amount)
        shown = next
        risen = false
        withAnimation(.easeOut(duration: 0.9).delay(0.05)) { risen = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if shown?.id == next.id { shown = nil }
        }
    }
}

/// Tells `CoinFlights` where coins should land: the frame of the view it sits behind, in global coordinates.
struct CoinTargetReporter: View {
    @Environment(CoinFlights.self) private var flights: CoinFlights?

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { flights?.target = proxy.frame(in: .global) }
                .onChange(of: proxy.frame(in: .global)) { _, frame in flights?.target = frame }
        }
    }
}
