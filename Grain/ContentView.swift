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
    @State private var ritual = SealRitual()
    @State private var coinFlights = CoinFlights()
    @State private var showsShop = false
    private var jar: JarSceneController { store.jar }

    var body: some View {
        ZStack(alignment: .bottom) {
            JarStage(jar: jar)
                .overlay { JarInspectLayer(jar: jar).allowsHitTesting(!ritual.isActive) }
                .ignoresSafeArea()

            Group {
                ViewToggle(jar: jar)
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                // Behind the sidebar, clipped at its right edge: the drawer slides out from under that edge.
                ShopDrawerLayer(store: store, isOpen: $showsShop)
                    .padding(.leading, 14 + GoalsSidebarView.width)
                    .padding(.vertical, 14)
                    .padding(.bottom, 84)

                GoalsSidebarView(store: store, showsShop: $showsShop)
                    .padding(14)
                    .padding(.bottom, 84)  // stays clear of the jar counter
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

            HStack(spacing: 10) {
                JarCounter(count: store.activeMonthEntries.count, pulse: store.completionPulse)
                if store.needsMonthSeal {
                    SealButton(monthName: store.activeMonthName) { ritual.start(store: store) }
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
            .padding(.bottom, 18)
            .hudHidden(ritual.isActive)

            if ritual.isActive {
                SealRitualOverlay(ritual: ritual, jar: jar)
                    .transition(.opacity)
            }

            CoinFlightLayer(flights: coinFlights, jar: jar)
        }
        .environment(coinFlights)
        .animation(.snappy(duration: 0.28), value: jar.selectedMonthID)
        .animation(.easeInOut(duration: 0.4), value: ritual.isActive)
        .animation(.snappy(duration: 0.3), value: store.needsMonthSeal)
        .background {
            if jar.selectedMonthID != nil {
                Button("") { jar.selectMonth(nil) }
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
            #if DEBUG
            // Dev shortcut: run the seal ritual on demand, even mid-month (archives under the current month).
            // Debug builds only: in a release a stray ⌘⇧S must never seal someone's month early.
            Button("") { ritual.start(store: store) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .hidden()
            #endif
        }
        .frame(minWidth: 760, minHeight: 560)
        .task { jar.preloadModels() }
        .onAppear(perform: wireOverflowCoins)
        .onAppear { applyShopAppearance(animated: false) }
        .onChange(of: store.equippedShopItems) { applyShopAppearance(animated: true) }
        .onChange(of: store.today) { applyShopAppearance(animated: true) }  // Auto-Season turns with the month
        // The shop and a month card opened on the left would share the space beside the sidebar: the newer one wins.
        .onChange(of: selectedMonth?.id) { _, id in if id != nil, jar.selectedMonthIsOnRight { showsShop = false } }
        .onChange(of: showsShop) { _, open in if open, selectedMonth != nil, jar.selectedMonthIsOnRight { jar.selectMonth(nil) } }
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

/// Quiet count of the keepsakes in the active jar, centered under the scene.
/// This month's tasks done: every completion counts, even once the jar is full and nothing more drops in.
/// Each check-off gives the number a small bump, so a completion never goes unanswered.
private struct JarCounter: View {
    let count: Int
    /// Changes on every completion.
    let pulse: Int

    var body: some View {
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
                .overlay { shape.fill(GrainUI.cream.opacity(0.62)) }
                .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        }
        .environment(\.colorScheme, .light)
        .animation(.snappy, value: count)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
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
    ContentView(store: GoalStore(fileURL: nil))
        .frame(width: 1100, height: 760)
}
