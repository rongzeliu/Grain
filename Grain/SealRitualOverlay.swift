//
//  SealRitualOverlay.swift
//  Grain
//

import AVFoundation
import Observation
import QuartzCore
import SwiftUI

/// Runs the end-of-month seal: zoom in → count up → click to seal (cork pop, matte stars) → the jar floats onto the
/// shelf with the camera following → the month is archived → the camera stays on the shelf until a click → a fresh
/// desk jar appears.
@Observable
final class SealRitual {
    enum Phase: Equatable { case idle, zooming, counting, awaitingClick, sealing, flying, archiving, lingering, returning }

    private(set) var phase: Phase = .idle
    /// The number on screen during the count-up.
    private(set) var displayedCount = 0
    private(set) var total = 0
    private(set) var monthName = ""

    /// True for a beat when the count lands on the total: the number pops 1.0 → 1.08 → 1.0.
    private(set) var settlePop = false

    var isActive: Bool { phase != .idle }
    var showsCounter: Bool { phase == .counting || phase == .awaitingClick }

    @ObservationIgnored private weak var store: GoalStore?
    @ObservationIgnored private let sounds = SoundManager.shared

    /// Starts the ritual for the active month (also mid-month, from the dev shortcut). Ignored if one is running
    /// or the jar is being held.
    func start(store: GoalStore) {
        guard phase == .idle, store.jar.beginSealRitual() else { return }
        self.store = store
        total = store.activeMonthEntries.count
        monthName = store.activeMonthName
        displayedCount = 0
        phase = .zooming
        sounds.preloadAll()  // no-op once loaded at launch
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(JarSceneController.ritualZoomDuration))
            await self?.countUp()
        }
    }

    /// 0 → total, eased in and out: a slow first beat, a readable roll through the middle, and a slow landing on the
    /// total with a small settle pop. Waits on absolute deadlines, so it never drifts.
    private func countUp() async {
        phase = .counting
        let schedule = Self.countSchedule(target: total)
        let clock = ContinuousClock()
        let start = clock.now
        var elapsed = 0.0
        for step in schedule {
            elapsed += step.delay
            try? await Task.sleep(until: start + .seconds(elapsed), clock: clock)
            displayedCount = step.value
            if step.value == total {
                sounds.play(.counterTick, volume: 0.8, rate: 0.94)  // the landing beat: a little warmer and fuller
            } else {
                sounds.play(.counterTick, volume: 0.65, pitchVariation: 0.015)
            }
        }
        displayedCount = total
        settlePop = true
        try? await Task.sleep(for: .milliseconds(110))
        settlePop = false
        // Nothing but the slow rays is moving now, so any loading it causes can't be seen
        if let store { store.jar.readyFlight(month: ArchivedMonth.names(for: store.activeMonthID).label) }
        try? await Task.sleep(for: .milliseconds(160))
        phase = .awaitingClick
    }

    /// First beat (0 → 1) and last beat (into the total): deliberate, so the count starts and lands with weight.
    static let firstTickDelay = 0.28
    static let lastTickDelay = 0.32
    /// How many ticks the opening and landing slowdowns reach into (exponential falloff, in ticks).
    static let easeInTicks = 1.2
    static let easeOutTicks = 1.6
    /// Range for the cruising delay in the middle of the count.
    static let cruiseDelayRange = 0.03...0.14
    /// Longest the count may run.
    static let maxCountDuration = 3.2

    /// Unhurried total for a count: ~1.5 s for 5, ~2.0 s for 15, ~2.8 s for 30, at most 3.2 s.
    static func countDuration(target: Int) -> Double {
        min(maxCountDuration, 1.2 + 0.053 * Double(target))
    }

    /// U-shaped delays for `ticks` ticks: slow first beat, a steady readable cruise, a slow final beat. The cruise
    /// delay is solved so the whole count takes `duration` (within `cruiseDelayRange`).
    static func easedDelays(ticks: Int, duration: Double) -> [Double] {
        guard ticks > 1 else { return ticks == 1 ? [lastTickDelay] : [] }
        let n = Double(ticks)
        let opening = (0..<ticks).map { exp(-Double($0) / easeInTicks) }          // 1 at the first tick
        let landing = (0..<ticks).map { exp(-(n - 1 - Double($0)) / easeOutTicks) } // 1 at the last tick
        let a = opening.reduce(0, +), b = landing.reduce(0, +)
        // Σ cruise + (first − cruise)·opening + (last − cruise)·landing = duration
        let solved = (duration - firstTickDelay * a - lastTickDelay * b) / max(n - a - b, 0.5)
        let cruise = min(max(solved, cruiseDelayRange.lowerBound), cruiseDelayRange.upperBound)
        return (0..<ticks).map { i in
            max(cruise * 0.8, cruise + (firstTickDelay - cruise) * opening[i] + (lastTickDelay - cruise) * landing[i])
        }
    }

    /// The (delay, value) of every tick. Steps by +1 through every number whenever that fits at a readable pace
    /// (every monthly count up to well past 60). Only very large totals use fewer ticks than numbers: the first and
    /// last few still go +1, and the extra is spread over the fast middle.
    static func countSchedule(target: Int) -> [(delay: Double, value: Int)] {
        guard target > 0 else { return [] }
        let duration = countDuration(target: target)
        var ticks = target
        var delays = easedDelays(ticks: ticks, duration: duration)
        if delays.reduce(0, +) > duration + 0.05 {
            // Too many numbers to show one by one in time: fewest-ticks that fit at the fastest cruise.
            while ticks > 2, delays.reduce(0, +) > duration {
                ticks -= max(1, ticks / 40)
                delays = easedDelays(ticks: ticks, duration: duration)
            }
        }
        guard ticks < target else { return delays.enumerated().map { ($0.element, $0.offset + 1) } }

        // Extra beyond +1 per tick, weighted toward the fastest ticks (zero where the delay is ≥ 2× the cruise).
        let cruise = delays.min() ?? 1
        let weights = delays.map { pow(max(0, cruise / $0 - 0.5), 2) }
        let totalWeight = weights.reduce(0, +)
        let extra = target - ticks
        let shares = weights.map { Double(extra) * $0 / totalWeight }
        var steps = shares.map { 1 + Int($0.rounded(.down)) }
        let order = shares.indices.sorted { shares[$0] - shares[$0].rounded(.down) > shares[$1] - shares[$1].rounded(.down) }
        for index in order.prefix(target - steps.reduce(0, +)) { steps[index] += 1 }
        var value = 0
        return zip(delays, steps).map { delay, step in
            value += step
            return (delay, value)
        }
    }

    /// The click: seals the jar, sends it to the shelf and archives the month. The camera then stays on the shelf
    /// until `returnToDesk()`.
    func seal() {
        guard phase == .awaitingClick, let store else { return }
        let jar = store.jar
        phase = .sealing
        jar.sealJarWithCork()
        Task { [weak self] in
            guard let self else { return }
            // The cork seats (and the stars burst) at 84% of the pop: thwop, then the chime just after.
            try? await Task.sleep(for: .seconds(JarSceneController.corkPopDuration * 0.84))
            sounds.play(.lidSeal, volume: 0.9)
            try? await Task.sleep(for: .milliseconds(100))
            sounds.play(.sealSuccess, volume: 0.6)  // ~3.5 dB under the thwop
            // While the stars drift, the month's label is slapped onto the glass like a sticker.
            try? await Task.sleep(for: .seconds(0.3))
            jar.applyMonthSticker()
            try? await Task.sleep(for: .seconds(JarSceneController.stickerApproach + JarSceneController.stickerPress))
            sounds.play(.stickerSlap, volume: 0.7)
            try? await Task.sleep(for: .seconds(JarSceneController.stickerSettle + 0.45))  // a beat to read it

            phase = .flying
            jar.flyJarToShelf(slotIndex: store.sealSlotIndex(slotCount: jar.shelfSlotCount))
            try? await Task.sleep(for: .seconds(JarSceneController.flightDuration))
            sounds.play(.thud, volume: 0.55)  // landing on the wood

            phase = .archiving
            let month = store.commitSeal()
            jar.revealSealedMonth(month.id)
            try? await Task.sleep(for: .seconds(JarSceneController.crossfadeDuration + 0.5))  // a beat before the prompt
            jar.restOnShelf()
            phase = .lingering
        }
    }

    /// The second click: back to the desk and its fresh jar.
    func returnToDesk() {
        guard phase == .lingering, let jar = store?.jar else { return }
        phase = .returning
        jar.finishSealRitual()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(JarSceneController.returnDuration))
            jar.endSealRitual()
            self?.phase = .idle
        }
    }
}

/// The ritual's HUD: a large editorial count above the jar and, once it settles, a quiet "Click to seal" below it.
/// Clicking the prompt or the jar itself seals. Once the jar is on the shelf, "Click to return to desk" waits at the
/// bottom, and a click anywhere goes back.
struct SealRitualOverlay: View {
    let ritual: SealRitual
    let jar: JarSceneController
    @State private var promptHovering = false

    /// Warm parchment for the wash behind the count and the halo on its glyphs.
    private static let parchment = Color(red: 0xF6 / 255, green: 0xEF / 255, blue: 0xE4 / 255)

    var body: some View {
        GeometryReader { proxy in
            let center = jarCenter(in: proxy.size)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { location in
                        if jar.ritualJarScreenRect(in: proxy.size)?.contains(location) == true { ritual.seal() }
                    }
                    .allowsHitTesting(ritual.phase == .awaitingClick)

                counter
                    .position(center)
                    .opacity(ritual.showsCounter ? 1 : 0)
                    .allowsHitTesting(false)

                if ritual.phase == .awaitingClick {
                    prompt("Click to seal") { ritual.seal() }
                        .position(x: center.x, y: center.y + 112)  // just under the count's caption
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }

                if ritual.phase == .lingering {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { ritual.returnToDesk() }
                    prompt("Click to return to desk", glowWidth: 1.6) { ritual.returnToDesk() }
                        .position(x: proxy.size.width / 2, y: proxy.size.height - 72)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                }
            }
        }
        .ignoresSafeArea()  // same frame as the scene, so projected jar points line up
        .animation(.easeInOut(duration: 0.45), value: ritual.phase)
        .animation(.easeOut(duration: 0.15), value: promptHovering)
    }

    /// The big number and its caption over a wide, feathered parchment wash; no edges anywhere.
    private var counter: some View {
        VStack(spacing: 4) {
            Text("\(ritual.displayedCount)")
                .font(.system(size: 96, weight: .light, design: .serif))
                .monospacedDigit()  // digits keep their width, so the number never shifts as it climbs
                .scaleEffect(ritual.settlePop ? 1.08 : 1)
                .animation(.easeOut(duration: 0.1), value: ritual.settlePop)
            Text(ritual.total == 1 ? "goal in \(ritual.monthName)" : "goals in \(ritual.monthName)")
                .font(.system(size: 12, weight: .medium, design: .serif))
                .textCase(.uppercase)
                .tracking(2)
                .opacity(0.75)
        }
        .foregroundStyle(GrainUI.ink.opacity(0.88))
        // A soft parchment halo keeps the strokes crisp even with a dark keepsake right behind them.
        .shadow(color: Self.parchment.opacity(0.6), radius: 10)
        .background {
            RadialGradient(
                stops: [
                    .init(color: Self.parchment.opacity(0.78), location: 0),
                    .init(color: Self.parchment.opacity(0.72), location: 0.4),
                    .init(color: Self.parchment.opacity(0.4), location: 0.68),
                    .init(color: Self.parchment.opacity(0.12), location: 0.86),
                    .init(color: Self.parchment.opacity(0), location: 1),
                ],
                center: .center, startRadius: 0, endRadius: 170)
                .frame(width: 340, height: 340)
                .scaleEffect(x: 1.3, y: 0.82)  // wider than tall, to cushion the caption too
        }
        .accessibilityElement(children: .combine)
    }

    private func prompt(_ title: LocalizedStringKey, glowWidth: CGFloat = 1, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(GrainUI.ink.opacity(promptHovering ? 0.9 : 0.68))
                .underline(true, color: GrainUI.ink.opacity(promptHovering ? 0.5 : 0.25))
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background {
                    // Same feathered parchment as the count, just smaller.
                    // Reaches past the label's ends, so it fades to zero before any edge.
                    // Eases out, so it stays edgeless over the dark shelf wall too.
                    RadialGradient(stops: [.init(color: Self.parchment.opacity(0.78), location: 0),
                                           .init(color: Self.parchment.opacity(0.66), location: 0.3),
                                           .init(color: Self.parchment.opacity(0.36), location: 0.56),
                                           .init(color: Self.parchment.opacity(0.12), location: 0.78),
                                           .init(color: Self.parchment.opacity(0.03), location: 0.91),
                                           .init(color: Self.parchment.opacity(0), location: 1)],
                                   center: .center, startRadius: 0, endRadius: 100)
                        .frame(width: 200, height: 200)
                        .scaleEffect(x: glowWidth, y: 0.4)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { promptHovering = $0 }
        .keyboardShortcut(.defaultAction)
    }

    /// Middle of the jar body on screen (falls back to the view's center), kept inside the visible area.
    private func jarCenter(in size: CGSize) -> CGPoint {
        guard let rect = jar.ritualJarScreenRect(in: size) else { return CGPoint(x: size.width / 2, y: size.height / 2) }
        let visible = rect.intersection(CGRect(origin: .zero, size: size))
        let box = visible.isNull ? rect : visible
        return CGPoint(x: min(max(box.midX, 160), size.width - 160), y: min(max(box.midY, 90), size.height - 130))
    }
}
