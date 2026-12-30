//
//  ContentView.swift
//  Grain
//
//  Created by Robin Liu on 2026-12-26.
//

import AppKit
import SceneKit
import SwiftUI

struct ContentView: View {
    let store: GoalStore
    let window: WindowController
    @State private var ritual = SealRitual()
    @State private var coinFlights = CoinFlights()
    @State private var showsShop = false
    /// The goals sidebar hidden: focus mode, a closer, calmer desk.
    @AppStorage("sidebar.collapsed") private var sidebarCollapsed = false
    @AppStorage("sidebar.tab") private var sidebarTab: SidebarTab = .today
    /// In focus mode, the pointer has been still for a while: the remaining controls fade away.
    @State private var pointerIdle = false
    @State private var idleTimer: Task<Void, Never>?
    /// "Break down a new goal", opened from the new month's card.
    @State private var breakdown: GoalMoldView.Request?
    @State private var showsBrief = false
    /// The totals by pillar, open above the task counter.
    @State private var showsTotals = false
    /// The small window's list of today's goals.
    @State private var showsSmallList = false
    private var jar: JarSceneController { store.jar }

    /// Onboarding, the ritual and sheets are laid out for the full window.
    private var needsFullWindow: Bool {
        !store.hasCompletedOnboarding || ritual.isActive || showsBrief || breakdown != nil
    }

    private var deskFraming: DeskFraming { window.isSmall ? .small : sidebarCollapsed ? .focus : .regular }

    /// Focus mode on the desk with nothing going on: the corner controls step out of the way until the pointer moves.
    private var chromeResting: Bool {
        if window.isSmall { return pointerIdle && !showsSmallList && !jar.isInspecting }
        return sidebarCollapsed && pointerIdle && jar.currentView == .desk && store.hasCompletedOnboarding
            && !ritual.isActive && selectedMonth == nil && !showsShop && !showsTotals && !jar.isInspecting
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            JarStage(jar: jar)
                .overlay { JarInspectLayer(jar: jar).allowsHitTesting(!ritual.isActive) }
                .ignoresSafeArea()

            if window.isSmall {
                SmallWindowView(store: store, showsList: $showsSmallList, isResting: chromeResting,
                                onExpand: { window.expand() },
                                onSeal: sealFromSmallWindow,
                                onAddGoal: {
                                    sidebarCollapsed = false
                                    sidebarTab = .today
                                    window.expand()
                                })
            } else {
                Group {
                    HStack(spacing: 8) {
                        if window.canSwitch { ShrinkButton { window.shrink() } }
                        ViewToggle(jar: jar)
                            .spotlightAnchor(.viewToggle)
                    }
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .opacity(chromeResting ? 0 : 1)

                    // Behind the sidebar, clipped at its right edge: the drawer slides out from under that edge.
                    ShopDrawerLayer(store: store, isOpen: $showsShop)
                        .padding(.leading, 14 + GoalsSidebarView.width)
                        .padding(.vertical, 14)
                        .padding(.bottom, 84)

                    GoalsSidebarView(store: store, showsShop: $showsShop)
                        .spotlightAnchor(.sidebar)
                        .padding(14)
                        .padding(.bottom, 84)  // stays clear of the jar counter
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .opacity(chromeResting ? 0 : 1)  // (only the small show-goals button is left in focus mode)
                }
                .hudHidden(ritual.isActive)

                // Opens on the side away from the picked jar, so the lifted jar stays in view: on the right (under the
                // Desk | Shelf toggle), or just past the goals sidebar on the left.
                if let month = selectedMonth {
                    let onLeft = jar.selectedMonthIsOnRight
                    MonthInspectorView(month: month) { jar.selectMonth(nil) }
                        .padding(.top, onLeft ? 14 : 58)
                        .padding(.leading, onLeft ? 14 + GoalsSidebarView.width + 12 : 14)
                        .padding(.trailing, 14)
                        .padding(.bottom, 84)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: onLeft ? .topLeading : .topTrailing)
                        .transition(.move(edge: onLeft ? .leading : .trailing).combined(with: .opacity))
                        .id(month.id)
                }

                if store.needsGoalReview, jar.currentView == .desk, !ritual.isActive, !showsTotals {
                    NewMonthCard(monthName: store.activeMonthName, hasGoals: !store.weekly.isEmpty,
                                 onKeep: { store.markGoalsReviewed() },
                                 onReview: { showsBrief = true },
                                 onBreakDown: { breakdown = .init() })
                        .spotlightAnchor(.monthCard)
                        .padding(.bottom, 92)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                HStack(spacing: 10) {
                    JarCounter(count: store.activeMonthEntries.count, pulse: store.completionPulse, isOpen: $showsTotals)
                        .overlay(alignment: .top) {
                            // Stands on the counter's top edge: an alignment guide is lost through the transition.
                            Color.clear.frame(height: 0).overlay(alignment: .bottom) {
                                if showsTotals {
                                    PillarTotalsPanel(totals: store.pillarTotals) { showsTotals = false }
                                        .fixedSize()
                                        .padding(.bottom, 10)
                                        .transition(.opacity.combined(with: .offset(y: 6)))
                                }
                            }
                        }
                        .spotlightAnchor(.jarCounter)
                        .opacity(chromeResting ? 0 : 1)
                    if store.needsMonthSeal {
                        SealButton(monthName: store.activeMonthName) { ritual.start(store: store) }
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                }
                .padding(.bottom, 18)
                .hudHidden(ritual.isActive)
            }

            if ritual.isActive {
                SealRitualOverlay(ritual: ritual, jar: jar)
                    .transition(.opacity)
            }

            CoinFlightLayer(flights: coinFlights, jar: jar)
        }
        // First launch only (no goals, no history): the parchment cutscene, then the spotlight tour, which finds the
        // sidebar, view toggle, coin counter and jar counter through their spotlight anchors (so it follows resizes).
        .overlayPreferenceValue(SpotlightAnchorKey.self) { anchors in
            if !store.hasCompletedOnboarding, !ritual.isActive {
                GeometryReader { proxy in
                    OnboardingView(store: store, targets: anchors.mapValues { proxy[$0] },
                                   onOpenShop: { showsShop = true })
                }
                .transition(.opacity)
            } else if store.needsMonthGuide, !showsBrief, breakdown == nil, anchors[.monthCard] != nil {
                // The first new month: the guide starts on its card and goes on in the brief.
                GeometryReader { proxy in
                    Spotlight(rect: anchors[.monthCard].map { proxy[$0] }, side: .above,
                              stop: 1, count: MonthBriefView.guideLength,
                              title: "A fresh start every month",
                              message: "Last month's jar is on the shelf. Take a minute to see how your goals went before you go on.",
                              skipTitle: "Not now", nextTitle: "Show me",
                              onSkip: { store.completeMonthGuide() }, onNext: { showsBrief = true })
                }
                .environment(\.colorScheme, .light)
                .transition(.opacity)
            }
        }
        .overlay { WindowDragStrip() }  // over onboarding too
        .environment(coinFlights)
        // Existing goals stay as they are; the card only leaves once a goal was actually added.
        .sheet(item: $breakdown) { request in
            GoalMoldView(request: request) { goal in
                store.add(goal)
                store.markGoalsReviewed()
            }
        }
        .sheet(isPresented: $showsBrief) {
            MonthBriefView(store: store, showsGuide: store.needsMonthGuide) {
                sidebarCollapsed = false
                sidebarTab = .week
            }
            .onDisappear { store.completeMonthGuide() }
        }
        // Any pointer movement brings the controls back; in focus mode they rest again after a few still seconds.
        .background { WindowReader(controller: window, onPointerMove: noteActivity).ignoresSafeArea() }
        .onChange(of: chromeResting) { _, resting in window.setButtonsHidden(resting) }
        .onChange(of: needsFullWindow, initial: true) { _, needed in
            window.needsFullWindow = needed
            if needed { window.expand() }
        }
        .animation(.easeInOut(duration: 0.8), value: chromeResting)
        .animation(.snappy(duration: 0.28), value: jar.selectedMonthID)
        .animation(.easeInOut(duration: 0.45), value: store.hasCompletedOnboarding)
        .animation(.easeInOut(duration: 0.4), value: ritual.isActive)
        .animation(.snappy(duration: 0.3), value: store.needsMonthSeal)
        .animation(.easeOut(duration: 0.35), value: store.needsGoalReview)
        .animation(.easeInOut(duration: 0.35), value: store.hasSeenMonthGuide)
        .animation(.easeOut(duration: 0.18), value: showsTotals)
        .onChange(of: ritual.isActive) { _, active in if active { showsTotals = false } }
        .background {
            if showsTotals {
                Button("") { showsTotals = false }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            } else if jar.selectedMonthID != nil {
                Button("") { jar.selectMonth(nil) }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
            #if DEBUG
            // Dev shortcut: run the seal ritual on demand, even mid-month (archives under the current month).
            // Debug builds only: in a release a stray ⌘⇧S must never seal someone's month early.
            Button("") { if !window.isSmall { ritual.start(store: store) } }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .hidden()
            #endif
        }
        // The title bar's strip is a safe area on top of this, so the small height leaves room for it.
        .frame(minWidth: window.isSmall ? WindowController.smallMinimum.width : WindowController.fullMinimum.width,
               minHeight: window.isSmall ? WindowController.smallMinimum.height - 32 : WindowController.fullMinimum.height)
        .task { jar.preloadModels() }
        .onAppear {
            jar.setDeskFraming(deskFraming, animated: false)
            noteActivity()
        }
        .onChange(of: sidebarCollapsed) {
            jar.setDeskFraming(deskFraming)
            noteActivity()
        }
        .onChange(of: window.isSmall) { _, small in
            showsShop = false
            showsTotals = false
            showsSmallList = false
            // At once, like the window's size. Before the view, so a return from the shelf goes straight to it.
            jar.setDeskFraming(deskFraming, animated: false)
            if small { jar.setView(.desk) }
            noteActivity()
        }
        .onAppear(perform: wireOverflowCoins)
        .onAppear { applyShopAppearance(animated: false) }
        .onChange(of: store.equippedShopItems) { applyShopAppearance(animated: true) }
        .onChange(of: store.today) { applyShopAppearance(animated: true) }  // Auto-Season turns with the month
        // The shop and a month card opened on the left would share the space beside the sidebar: the newer one wins.
        .onChange(of: selectedMonth?.id) { _, id in if id != nil, jar.selectedMonthIsOnRight { showsShop = false } }
        .onChange(of: showsShop) { _, open in if open, selectedMonth != nil, jar.selectedMonthIsOnRight { jar.selectMonth(nil) } }
    }

    /// The pointer moved: controls show, and (in focus mode) rest again after a few seconds of stillness.
    private func noteActivity() {
        if pointerIdle { pointerIdle = false }
        idleTimer?.cancel()
        guard sidebarCollapsed || window.isSmall else { return }
        idleTimer = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            pointerIdle = true
        }
    }

    /// The ritual needs the whole desk: the window opens up, and it starts once the desk is in view.
    private func sealFromSmallWindow() {
        window.expand()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard store.needsMonthSeal, !window.isSmall else { return }
            ritual.start(store: store)
        }
    }

    /// A completion with the jar full: the keepsake that would have dropped pops up over the jar and poofs, and if
    /// it earned a coin, the coin flies from the poof into the sidebar counter.
    private func wireOverflowCoins() {
        let flights = coinFlights
        store.onOverflow = { [jar] overflow in
            guard let coin = overflow.coin else {
                jar.poofOverflowKeepsake(overflow.item)
                return
            }
            flights.expect(coin.amount)
            jar.poofOverflowKeepsake(overflow.item) { origin in flights.launch(coin.amount, from: origin) }
        }
    }

    /// Puts the equipped shop items into the scene.
    private func applyShopAppearance(animated: Bool) {
        jar.applyShopAppearance(desk: store.equippedItem(in: .desk).id, jar: store.equippedItem(in: .jar).id,
                                window: store.equippedItem(in: .window).id, animated: animated)
    }

    private var selectedMonth: ArchivedMonth? {
        guard let id = jar.selectedMonthID else { return nil }
        return store.archivedMonths.first { $0.id == id }
    }
}

private extension View {
    /// Fades HUD chrome away (and makes it unclickable) while the seal ritual has the stage.
    func hudHidden(_ hidden: Bool) -> some View {
        opacity(hidden ? 0 : 1).allowsHitTesting(!hidden)
    }
}

/// "Seal November" beside the counter once the month is over: same quiet surface, a touch of terracotta.
private struct SealButton: View {
    let monthName: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text("Seal \(monthName)")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(GrainUI.terracotta.opacity(isHovering ? 1 : 0.85))
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    shape.fill(.ultraThinMaterial)
                        .overlay { shape.fill(GrainUI.cream.opacity(isHovering ? 0.8 : 0.62)) }
                        .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                }
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .light)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
        .help("Seal \(monthName)'s jar and put it on the shelf")
    }
}

/// A new month on the desk: look back at the weekly goals and adjust them, keep them as they are, or break down a
/// new one alongside them. Small and above the jar counter, so nothing waits on it; the shelf's sealed jars are never touched by either choice.
private struct NewMonthCard: View {
    let monthName: String
    let hasGoals: Bool
    let onKeep: () -> Void
    let onReview: () -> Void
    let onBreakDown: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("A fresh jar for \(monthName)")
                    .font(.system(size: 14, weight: .regular, design: .serif))
                    .foregroundStyle(GrainUI.ink.opacity(0.88))
                Text(hasGoals ? "See how your weekly goals went, and adjust them?" : "Start with something small this month?")
                    .font(.system(size: 11.5))
                    .foregroundStyle(GrainUI.ink.opacity(0.55))
                TextLink(title: "+ Break down a new goal", size: 11.5, action: onBreakDown)
                    .padding(.top, 3)
            }
            HStack(spacing: 8) {
                if hasGoals {
                    CardButton(title: "Keep", prominent: false, action: onKeep)
                    CardButton(title: "Review goals", prominent: true, action: onReview)
                } else {
                    CardButton(title: "Not now", prominent: false, action: onKeep)
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(GrainUI.cream.opacity(0.72)) }
                .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
        }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
    }

    private struct CardButton: View {
        let title: String
        let prominent: Bool
        let action: () -> Void
        @State private var isHovering = false

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(prominent ? GrainUI.cream : GrainUI.ink.opacity(isHovering ? 0.85 : 0.65))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                        if prominent {
                            shape.fill(GrainUI.forest.opacity(isHovering ? 1 : 0.9))
                        } else {
                            shape.fill(GrainUI.ink.opacity(isHovering ? 0.07 : 0.04))
                        }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
        }
    }
}

/// Quiet count of the keepsakes in the active jar, centered under the scene.
/// This month's tasks done: every completion counts, even once the jar is full and nothing more drops in.
/// Each check-off gives the number a small bump, so a completion never goes unanswered.
/// Clicking it opens the totals by pillar.
private struct JarCounter: View {
    let count: Int
    /// Changes on every completion.
    let pulse: Int
    @Binding var isOpen: Bool
    @State private var isHovering = false

    var body: some View {
        Button { isOpen.toggle() } label: { label }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .environment(\.colorScheme, .light)
            .help(isOpen ? "Close" : "Totals by pillar")
            .accessibilityHint("Shows totals by pillar")
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text("\(count)")
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(GrainUI.ink.opacity(0.88))
                .keyframeAnimator(initialValue: 1.0, trigger: pulse) { content, scale in
                    content.scaleEffect(scale, anchor: .bottom)
                } keyframes: { _ in
                    CubicKeyframe(1.12, duration: 0.09)
                    SpringKeyframe(1.0, duration: 0.3, spring: .init(duration: 0.3, bounce: 0.35))
                }
            Text(count == 1 ? "task done" : "tasks done")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(GrainUI.ink.opacity(0.5))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(GrainUI.cream.opacity(isHovering || isOpen ? 0.8 : 0.62)) }
                .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.snappy, value: count)
        .accessibilityElement(children: .combine)
    }
}

/// What's been done in each pillar, this month and over every month. It stands just above the task counter.
private struct PillarTotalsPanel: View {
    let totals: PillarTotals
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("Tasks done").gridColumnAlignment(.leading)
                    Text("This month")
                    Text("All time")
                }
                .font(.system(size: 10.5))
                .foregroundStyle(GrainUI.ink.opacity(0.5))
                ForEach(Pillar.allCases) { pillar in
                    GridRow {
                        HStack(spacing: 7) {
                            PillarDot(pillar: pillar)
                            Text(pillar.title).font(.system(size: 12))
                        }
                        number(totals.month[pillar] ?? 0)
                        number(totals.allTime[pillar] ?? 0)
                    }
                    .accessibilityElement(children: .combine)
                }
                InspectorHairline().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    Text("Total").font(.system(size: 12, weight: .medium))
                    number(totals.month.values.reduce(0, +))
                    number(totals.allTime.values.reduce(0, +))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(GrainUI.ink.opacity(0.85))
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .fixedSize()
        .background { FrostedPanel(cornerRadius: 14) }
        // Reaches down over the counter, whose own click closes the panel.
        .background { OutsideClickReader(onClick: onClose).padding(.bottom, -64) }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Totals by pillar")
    }

    private func number(_ value: Int) -> some View {
        Text("\(value)")
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(GrainUI.ink.opacity(value == 0 ? 0.35 : 0.8))
    }
}

/// Hosts the SceneKit view (drawing on demand, see `JarSceneView`). It reads nothing that changes, so drops, the item counter and view
/// switches never rebuild it. Free camera control is off so the room framing can't be broken.
private struct JarStage: View {
    let jar: JarSceneController

    var body: some View {
        JarSceneView(jar: jar)
    }
}

/// Transparent layer over the scene: in desk view, a drag that starts on the jar turns it
/// (left/right spins freely, up/down tilts up to 18°), and releasing springs it back upright.
private struct JarInspectLayer: View {
    let jar: JarSceneController
    @State private var isDraggingJar = false
    @State private var isHoveringJar = false
    @State private var isHoveringMonthJar = false

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        isHoveringJar = jar.jarScreenRect(in: proxy.size)?.contains(location) ?? false
                        isHoveringMonthJar = jar.monthID(at: location, in: proxy.size) != nil
                    case .ended:
                        isHoveringJar = false
                        isHoveringMonthJar = false
                    }
                    updateCursor()
                }
                // Shelf view: clicking a month jar opens it; clicking anywhere else closes the inspector.
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { value in
                        jar.handleShelfClick(at: value.location, in: proxy.size)
                    }
                )
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if !isDraggingJar {
                                guard jar.jarScreenRect(in: proxy.size)?.contains(value.startLocation) ?? false else { return }
                                isDraggingJar = true
                                jar.beginInspecting()
                                updateCursor()
                            }
                            jar.updateInspection(translation: value.translation)
                        }
                        .onEnded { _ in
                            guard isDraggingJar else { return }
                            isDraggingJar = false
                            jar.endInspecting()
                            updateCursor()
                        }
                )
        }
        .onChange(of: jar.currentView) { isHoveringJar = false; isHoveringMonthJar = false; updateCursor() }
    }

    private func updateCursor() {
        if isDraggingJar {
            NSCursor.closedHand.set()
        } else if isHoveringJar {
            NSCursor.openHand.set()
        } else if isHoveringMonthJar {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }
    }
}

/// Beside the Desk / Shelf pill: shrinks Grain to the small window.
private struct ShrinkButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GrainUI.ink.opacity(0.75))
                .frame(width: 32, height: 32)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background {
            Circle()
                .fill(GrainUI.cream.opacity(0.95))
                .overlay { Circle().strokeBorder(GrainUI.ink.opacity(0.08)) }
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        }
        .help("Small window (⇧⌘M)")
        .accessibilityLabel("Small window")
    }
}

/// Top-right Desk / Shelf pill. The camera pan itself is animated by the scene controller.
private struct ViewToggle: View {
    let jar: JarSceneController
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(CameraView.allCases.enumerated()), id: \.element) { index, view in
                let isSelected = jar.currentView == view
                Button {
                    jar.setView(view)
                } label: {
                    Text(view.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? GrainUI.cream : GrainUI.ink.opacity(0.75))
                        .frame(minWidth: 54)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(GrainUI.terracotta)
                                    .matchedGeometryEffect(id: "selection", in: selection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                .help("\(view.title) view (⌘\(index + 1))")
            }
        }
        .padding(3)
        .background {
            Capsule()
                .fill(GrainUI.cream.opacity(0.95))
                .overlay { Capsule().strokeBorder(GrainUI.ink.opacity(0.08)) }
                .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
        }
        .animation(.snappy(duration: 0.3), value: jar.currentView)
    }
}

enum GrainUI {
    static let ink = Color(red: 0.29, green: 0.20, blue: 0.15)
    static let cream = Color(red: 0.965, green: 0.925, blue: 0.865)
    static let sand = Color(red: 0.90, green: 0.84, blue: 0.76)
    static let terracotta = Color(nsColor: GrainPalette.terracotta)
}

#Preview {
    ContentView(store: GoalStore(fileURL: nil), window: WindowController())
        .frame(width: 1100, height: 760)
}
