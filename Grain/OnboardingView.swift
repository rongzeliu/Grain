//
//  OnboardingView.swift
//  Grain
//

import AppKit
import SwiftUI

/// First launch only, in three parts:
/// 1. A full-screen parchment cutscene (the desk stays hidden): a fade-in welcome, why goals slip away, the Harada
///    Method's Mandala Chart, then picking a few recurring weekly goals. "Skip" leaves the story, not the tour.
/// 2. A spotlight tour over the live desk: everything dims except one element, framed, with a leader line to a
///    short callout. The highlighted element stays usable, so ticking a goal on the first stop drops a real keepsake.
///    Once someone presses Next, the tour is theirs to finish: "Skip tour" goes away.
/// 3. A closing card with a one-time gift of starter coins.
/// Finishing marks onboarding complete.
struct OnboardingView: View {
    let store: GoalStore
    /// Where the tour's elements are, in this view's coordinates (from `SpotlightAnchorKey`).
    var targets: [SpotlightTarget: CGRect] = [:]
    /// Opens the shop drawer (the closing card's "Visit the shop").
    var onOpenShop: () -> Void = {}

    /// 0…3 are the cutscene slides, 4…7 the tour stops, 8 the closing card.
    @State private var step: Int
    /// The goals to start with: one suggested pillar to begin; more are added on the goals slide if wanted.
    @State private var goals = Array(GoalStore.starterTemplates.prefix(1))
    /// The completion count when the tour started, to notice the first real check-off.
    @State private var pulseAtTourStart = 0
    /// Set by the first Next in the tour: from then on there's no "Skip tour".
    @State private var committedToTour = false
    /// Whether this run of onboarding gave the starter coins (false if they were claimed before).
    @State private var gaveStarterCoins = false
    @AppStorage("sidebar.collapsed") private var sidebarCollapsed = false
    /// Just stepped onto the desk with new goals: a short welcome before the tour starts.
    @State private var welcomingToDesk = false
    /// The tour opened from the desk welcome card: the desk is already in view, so the first stop comes straight in.
    @State private var tourFromWelcome = false

    /// The story: welcome, one goal (the January calendar), nibbles (the jar fills), the Mandala, the goals picker.
    static let slideCount = 5
    static let tourLength = 5
    static let finaleStep = slideCount + tourLength

    /// `initialStep` is for previews and tests: real first launches always begin at the welcome slide.
    init(store: GoalStore, targets: [SpotlightTarget: CGRect] = [:], onOpenShop: @escaping () -> Void = {},
         initialStep: Int = 0, initialDeskWelcome: Bool = false) {
        self.store = store
        self.targets = targets
        self.onOpenShop = onOpenShop
        _step = State(initialValue: initialStep)
        _committedToTour = State(initialValue: initialStep > Self.slideCount)
        _welcomingToDesk = State(initialValue: initialDeskWelcome && initialStep == Self.slideCount)
    }

    var body: some View {
        ZStack {
            if step < Self.slideCount {
                Cutscene(slide: $step, goals: $goals, onFinish: stepOntoDesk, onSkipIntro: skipIntro)
                    // Leaving for the desk: the parchment lifts away slowly, easing forward as it fades.
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 1.05))))
            } else if step == Self.slideCount && welcomingToDesk {
                DeskWelcomeCard(onContinue: startTour)
                    // Waits for the desk to settle into view, like the tour.
                    .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: 0.7).delay(1.1)),
                                            removal: .opacity))
            } else if step < Self.finaleStep {
                SpotlightTour(stop: step - Self.slideCount + 1, targets: targets,
                              checkedOff: store.completionPulse != pulseAtTourStart,
                              hasGoals: !store.weeklyInToday.isEmpty || !store.daily.isEmpty,
                              isOnShelf: store.jar.currentView == .shelf,
                              canSkip: !committedToTour,
                              onBack: back, onNext: next, onSkip: showFinale)
                    // Coming from the story, the tour waits for the desk to settle into view before dimming it; from the
                    // desk welcome (the desk already there) it comes straight in.
                    .transition(.asymmetric(insertion: .opacity.animation(tourFromWelcome
                                                                          ? .easeOut(duration: 0.3)
                                                                          : .easeInOut(duration: 0.7).delay(1.1)),
                                            removal: .opacity))
            } else {
                FinaleCard(coins: gaveStarterCoins ? GoalStore.starterCoins : 0,
                           onOpenDesk: finish,
                           onVisitShop: { finish(); onOpenShop() })
                    .transition(.opacity)
            }
        }
        .environment(\.colorScheme, .light)
        .onAppear {
            if step >= Self.slideCount { pulseAtTourStart = store.completionPulse }
            if step == Self.finaleStep { gaveStarterCoins = store.claimStarterCoins() }
        }
    }

    /// Saves the chosen goals and fades the parchment away to reveal the desk, with the sidebar open for the tour.
    private func stepOntoDesk() {
        store.addStarterGoals(goals.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty })
        welcomingToDesk = true
        enterTour()
    }

    /// From the desk welcome into the spotlight tour.
    private func startTour() {
        pulseAtTourStart = store.completionPulse
        tourFromWelcome = true
        withAnimation(.easeOut(duration: 0.25)) { welcomingToDesk = false }
    }

    /// "Skip" on the story slides: straight to the desk tour, no goals added.
    private func skipIntro() { enterTour() }

    private func enterTour() {
        // The story falls silent at once, not when its 1.2 s fade-out ends.
        Cutscene.closeStory()
        pulseAtTourStart = store.completionPulse
        sidebarCollapsed = false
        withAnimation(.easeInOut(duration: 1.2)) { step = Self.slideCount }
    }

    private func next() {
        committedToTour = true
        // Desk and Shelf: the first Next shows the shelf (as clicking Shelf or ⌘2 would); the next one moves on.
        if step == Self.slideCount + 2, store.jar.currentView != .shelf {
            store.jar.setView(.shelf)
            return
        }
        // Leaving the Desk and Shelf stop: back to the desk for the rest of the tour.
        if step == Self.slideCount + 2, store.jar.currentView != .desk { store.jar.setView(.desk) }
        if step < Self.finaleStep - 1 {
            withAnimation(.easeInOut(duration: 0.35)) { step += 1 }
        } else {
            showFinale()
        }
    }

    private func back() {
        guard step > Self.slideCount else { return }
        withAnimation(.easeInOut(duration: 0.35)) { step -= 1 }
    }

    private func showFinale() {
        if store.jar.currentView != .desk { store.jar.setView(.desk) }
        gaveStarterCoins = store.claimStarterCoins()
        withAnimation(.easeInOut(duration: 0.4)) { step = Self.finaleStep }
    }

    private func finish() {
        withAnimation(.easeInOut(duration: 0.45)) { store.completeOnboarding() }
    }
}

/// The paper's grain: a monochrome noise tile, made once and tiled at one texel per screen pixel, blended in soft
/// light so the parchment's shades deepen and lift a little, texel by texel, without graying it. It sits behind the
/// onboarding's text, cards and buttons, which stay crisp on top.
private struct PaperGrain: View {
    /// Soft light changes a near-white surface only slightly, so the tile goes in strongly to read as grain.
    static let strength = 0.55
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let tile = Self.tile {
            Rectangle()
                .fill(ImagePaint(image: Image(decorative: tile, scale: displayScale)))
                .opacity(Self.strength)
                .blendMode(.softLight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private static func image(_ pixels: [UInt8], side: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static let tile: CGImage? = {
        let side = 256
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double((state >> 33) & 0xFFFF) / 65_535
        }
        for index in 0..<(side * side) {
            // Gray around the middle (where soft light does nothing), most texels near it, a few further out.
            let value = (next() + next()) / 2
            let gray = UInt8(min(max(value, 0), 1) * 255)
            pixels[index * 4] = gray
            pixels[index * 4 + 1] = gray
            pixels[index * 4 + 2] = gray
        }
        return image(pixels, side: side)
    }()
}

// MARK: - Spotlight anchors

/// The desk elements the tour points at.
nonisolated enum SpotlightTarget: Hashable {
    case sidebar, viewToggle, coins, jarCounter
    // The first new month's guide: its card, then the first goal, its advice and the Start button in the brief.
    case monthCard, briefGoal, briefAdvice, briefStart
}

struct SpotlightAnchorKey: PreferenceKey {
    static let defaultValue: [SpotlightTarget: Anchor<CGRect>] = [:]
    static func reduce(value: inout [SpotlightTarget: Anchor<CGRect>], nextValue: () -> [SpotlightTarget: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this view's bounds as a tour target; `ContentView` resolves them for `OnboardingView`.
    func spotlightAnchor(_ target: SpotlightTarget) -> some View {
        // Merges with anchors reported inside this view (the coin counter sits inside the sidebar).
        transformAnchorPreference(key: SpotlightAnchorKey.self, value: .bounds) { $0[target] = $1 }
    }
}

// MARK: - Cutscene

private struct Cutscene: View {
    @Binding var slide: Int
    @Binding var goals: [GoalStore.StarterGoal]
    let onFinish: () -> Void
    let onSkipIntro: () -> Void
    /// The progress bar's own copy of the slide, updated together with its clock in one go (so no frame ever pairs
    /// a new slide with the last slide's clock).
    @State private var barSlide = 0
    /// Counts forward moves only: the segment just left fills the rest of the way on those, never on Back.
    @State private var barStep = 0
    /// The current slide's segment fills over its animation: when that animation started and how long it runs.
    @State private var barClock: BarClock?
    /// A clock started for a slide the bar hasn't moved to yet (its animation began before the bar heard of the
    /// change): taken up when it does.
    @State private var pendingBarClock: BarClock?
    /// The clock has run out (the timeline stops ticking).
    @State private var barDone = false
    /// The grain's two glass tinks during the drop (cancelled if the drop is cut short).
    @State private var dropSounds: Task<Void, Never>?
    /// The opener's fade-in: 1 shows the greeting, 2 the line under it, 3 the controls.
    @State private var introStage = 0
    /// The pillars slide zooming into its Fitness tile, on the way to the goals picker.
    @State private var zoomingIntoPillar = false
    @FocusState private var isFocused: Bool

    // The opener and the problem slide share one tall strip; the camera pans down it (0 = opener, 1 = problem).
    @State private var pan: CGFloat = 0
    @State private var panning = false
    @State private var stripHeight: CGFloat = 0
    @State private var periodRect: CGRect?
    @State private var headlineRect: CGRect?
    // The greeting's period, once it comes loose as a grain (its position is in screen coordinates).
    @State private var grainLoose = false
    @State private var grainPosition: CGPoint = .zero
    @State private var grainRipe = false
    @State private var grainRotation: Double = 0
    /// The fall's clock, in seconds: camera and grain physics are both computed from it.
    @State private var fall: CGFloat = 0
    @State private var grainFlight: GrainFlight?
    /// When the task-ball stream covering the move to the pillars started.
    /// Continue on the problem slide: it drifts down a little as it fades, before the pillars build in its place.
    @State private var leavingProblem = false

    private var isLastSlide: Bool { slide == OnboardingView.slideCount - 1 }
    private var chromeVisible: Bool { introStage >= 3 }
    private var isBusy: Bool { panning || leavingProblem || zoomingIntoPillar }
    private var contentWidth: CGFloat { [760, 700, 700, 760, 640][min(slide, 4)] }
    /// Slides 2 and 3 share the problem strip below the greeting (the calendar, then the jar filling).
    private var onStrip: Bool { slide <= 2 }
    private static let footerWidth: CGFloat = 700
    /// The extra space between the greeting and the problem slide, as a share of the window height.
    private static let dropGapShare: CGFloat = 0.35

    var body: some View {
        ZStack {
            // The paper and its grain sit behind everything: text, cards and buttons stay crisp on top.
            GrainUI.parchment
                .overlay { PaperGrain() }
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { if !isLastSlide, chromeVisible { advance() } }  // click anywhere to move on

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 16) {
                    SegmentedProgress(count: OnboardingView.slideCount, current: barSlide, step: barStep,
                                      clock: barClock, done: barDone)
                    // Only on the story slides: once someone is choosing goals, they're past skipping.
                    Button("Skip", action: onSkipIntro)
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(GrainUI.ink.opacity(0.45))
                        .help("Skip the story and go to the desk tour")
                        .opacity(isLastSlide ? 0 : 1)
                        .disabled(isLastSlide)
                }
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .opacity(chromeVisible ? 1 : 0)
                .zIndex(1)  // above slide 2's zoom

                ZStack {
                    if onStrip {
                        openerStrip
                            .opacity(leavingProblem ? 0 : 1)
                            .offset(y: leavingProblem ? 16 : 0)
                            .transition(.opacity)
                    } else {
                        Group {
                            if slide == 3 {
                                InspirationSlide(zoomingIn: zoomingIntoPillar, onPlay: { startBar(InspirationSlide.duration, for: 3) })
                            } else {
                                GoalsSlide(goals: $goals)
                            }
                        }
                        .id(slide)
                        // The goals picker grows out of the zoomed center tile; the rest cross-fade.
                        .transition(slide == 4
                                    ? .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96)), removal: .opacity)
                                    : .opacity)
                        .frame(maxWidth: contentWidth)
                        .padding(.horizontal, 40)
                        .padding(.vertical, 12)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // One fixed footer on every slide: Back keeps its place (hidden on the first slide) and the primary
                // button is pinned to the right edge, so neither moves when the button's label changes.
                HStack {
                    Button(action: goBack) {
                        Text("Back")
                            .font(.system(size: 12.5))
                            .foregroundStyle(GrainUI.ink.opacity(0.6))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(GrainUI.ink.opacity(0.055))
                            }
                            // A generous click target around the box; the box itself stays put.
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, -10)
                    .padding(.vertical, -8)
                    .opacity(slide > 0 ? 1 : 0)
                    .disabled(slide == 0)
                    Spacer()
                    PrimaryButton(title: continueTitle, action: advance)
                }
                .frame(maxWidth: Self.footerWidth)
                .padding(.horizontal, 40)
                .padding(.bottom, 32)
                .opacity(chromeVisible ? 1 : 0)
                .offset(y: chromeVisible ? 0 : 6)
            }

        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
            Self.storyClosed = false  // (back on the story: its sounds are live again)
            pan = slide >= 1 ? 1 : 0  // (the grain only exists once the period comes loose on Continue)
            barSlide = slide
            guard slide == 0 else { introStage = 3; return }
            startBar(1.85, for: 0)
            // The opener: the greeting rises in first, then its line, then the controls.
            withAnimation(.easeOut(duration: 0.7).delay(0.15)) { introStage = 1 }
            withAnimation(.easeOut(duration: 0.6).delay(0.75)) { introStage = 2 }
            withAnimation(.easeOut(duration: 0.5).delay(1.35)) { introStage = 3 }
        }
        // Arrow keys, Space and Return step through the slides (a focused text field keeps its own keys). Not past
        // the goals, though: a Return too many after typing one would finish the setup, so that takes the button.
        .onKeyPress(keys: [.return, .space, .rightArrow, .leftArrow]) { press in
            guard chromeVisible else { introStage = 3; return .handled }  // a key during the opener just finishes it
            if press.key == .leftArrow { goBack() } else if !isLastSlide { advance() }
            return .handled
        }
        .onChange(of: slide) { old, new in
            // Moving on, the segment just left fills the rest of the way (SegmentedProgress animates that); the new
            // one starts empty until its slide's animation begins. Slides 2 and 3 start their own clocks as they
            // play (a clock already started for the new slide is kept). Going back, nothing animates: the segment
            // left empties, and the one returned to shows where it stands.
            var instant = Transaction()
            instant.disablesAnimations = true
            // (In a fresh transaction: the slide may have changed in one that disables animations, which would stop
            // the bar's own fill-the-rest animation too.)
            if new > old {
                withTransaction(Transaction()) {
                    barStep += 1
                    barSlide = new
                }
            }
            withTransaction(instant) {
                barSlide = new
                if barClock?.slide != new {
                    barClock = pendingBarClock?.slide == new ? pendingBarClock : nil
                    barDone = false
                }
                pendingBarClock = nil
            }
            switch new {
            case 0 where old > 0:
                // Back to the greeting: its animation doesn't play again, so its segment is simply full.
                withTransaction(instant) {
                    barClock = BarClock(slide: 0, start: .distantPast, duration: 1)
                    barDone = true
                }
            case 4: startBar(GoalsSlide.entranceDuration, for: 4)
            default: break
            }
            // Whatever the last slide was still sounding stops; a soft page-slide carries the move.
            Self.hushStory()
            SoundManager.shared.playTransition(forward: new > old)
        }
        .onDisappear {
            dropSounds?.cancel()
            Self.hushStory()
            SoundManager.shared.stop([.slideWhoosh])
        }
    }

    /// Stops every story sound still playing: the grain's air, the tinks and pencil strokes, the jar's balls.
    static func hushStory() {
        SoundManager.shared.stop(SoundEffect.pencils + [.tink, .pop, .grainAir])
    }

    /// Set from the moment the story is left for the desk (Skip, or Continue on the goals) until it next appears:
    /// the slides stay on screen through their fade-out, and every sound they still have scheduled is dropped.
    static private(set) var storyClosed = false

    /// Leaving the story: silences it now and keeps anything it still has scheduled from sounding.
    static func closeStory() {
        storyClosed = true
        hushStory()
    }

    /// Fills `slide`'s segment over `duration` seconds, from now (a Replay starts it over, from empty).
    private func startBar(_ duration: Double, for slide: Int) {
        let clock = BarClock(slide: slide, start: .now, duration: duration)
        var instant = Transaction()
        instant.disablesAnimations = true
        if slide != barSlide {
            // The bar is still on the last slide (it moves in `onChange`, just after): keep this for then, so the
            // segment being left isn't shown against the wrong clock for a frame.
            pendingBarClock = clock
        } else {
            withTransaction(instant) {
                barClock = clock
                barDone = false
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            if barClock == clock { withTransaction(instant) { barDone = true } }
        }
    }

    /// The greeting above the problem slide, one window-height apart, panned as one; the loose grain lives here too.
    private var openerStrip: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            // Slide 2 sits a little further below the greeting than a window height, for a longer drop.
            VStack(spacing: height * Self.dropGapShare) {
                WelcomeSlide(stage: introStage, periodLoose: grainLoose || grainFlight != nil || pan > 0.5)
                    .frame(maxWidth: 760)
                    .padding(.horizontal, 40)
                    .frame(width: geometry.size.width, height: height)
                // Stays as it is (jar, tasks and all) while it fades out on Continue.
                ProblemSlide(phase: slide == 1 && !panning ? .focus : slide == 2 ? .nibbles : nil,
                             onPlay: { phase, duration in startBar(duration, for: phase == .focus ? 1 : 2) })
                    .frame(maxWidth: 700)
                    .padding(.horizontal, 40)
                    .frame(width: geometry.size.width, height: height)
            }
            .overlayPreferenceValue(OpenerAnchorKey.self) { anchors in
                GeometryReader { proxy in
                    let period = anchors["period"].map { proxy[$0] }
                    let headline = anchors["headline"].map { proxy[$0] }
                    Color.clear
                    .onAppear { periodRect = period; headlineRect = headline; stripHeight = height }
                    .onChange(of: period) { _, new in periodRect = new }
                    .onChange(of: headline) { _, new in headlineRect = new }
                    .onChange(of: height) { _, new in stripHeight = new }
                }
            }
            .modifier(OpenerCamera(clock: fall, pan: pan, travel: height * (1 + Self.dropGapShare), grain: grainFlight))
            // The loose grain before and after the fall, in screen coordinates.
            .overlay(alignment: .topLeading) {
                if grainLoose, let periodRect {
                    GrainBead(ripe: grainRipe, diameter: periodRect.width)
                        .rotationEffect(.degrees(grainRotation))
                        .position(grainPosition)
                        .allowsHitTesting(false)
                }
            }
        }
        // Clipped to the content area while the camera pans; once it's settled on the problem slide, unclipped, so
        // the slide's zoom can reach the window edges (the greeting above is off screen, its lower part empty).
        .clipShape(Rectangle().inset(by: (slide == 1 || slide == 2) && !panning ? -4000 : 0))
    }

    private var continueTitle: String {
        guard isLastSlide else { return "Continue" }
        let count = goals.filter { $0.isSelected && !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }.count
        return count == 0 ? "Step onto your desk" : "Start with \(count)"
    }

    private func advance() {
        guard !isBusy else { return }
        dropSounds?.cancel()
        switch slide {
        case 0: dropIntoProblem()
        case 1: withAnimation(.easeInOut(duration: 0.4)) { slide = 2 }  // the calendar gives way to the jar, in place
        case 2: flowIntoPillars()
        case 3: zoomIntoPillar()
        default: onFinish()
        }
    }

    /// The greeting's period comes loose as a grain and falls; the camera pans down with it to the problem slide,
    /// where it lands on the question mark, bounces once and rolls off the bottom.
    private func dropIntoProblem() {
        guard let period = periodRect, let headline = headlineRect, stripHeight > 0 else {
            withAnimation(.easeInOut(duration: 1.2)) { pan = 1; slide = 1 }
            return
        }
        panning = true
        // Strip coordinates: the greeting's period, and the top of the headline's question mark.
        let flight = GrainFlight(start: CGPoint(x: period.midX, y: period.midY), headline: headline,
                                 diameter: period.width)
        grainPosition = flight.start
        grainRotation = 0
        grainLoose = true
        withAnimation(.spring(duration: 0.3, bounce: 0.45)) { grainRipe = true }
        withAnimation(.easeOut(duration: 0.6)) { slide = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.3))
            // One physics clock from here: the drop, the hop, the roll and the fall out of view.
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                grainLoose = false
                grainFlight = flight
                fall = 0
            }
            withAnimation(.linear(duration: flight.duration)) { fall = flight.duration }
            dropSounds?.cancel()
            dropSounds = Task { @MainActor in await Self.playDropSounds(flight) }
            try? await Task.sleep(for: .seconds(flight.duration))
            withTransaction(instant) {
                pan = 1
                fall = 0
                grainFlight = nil
            }
            panning = false
        }
    }

    /// The drop's sound, on the same clock as the fall: a soft rush of air timed to swell as the grain reaches
    /// speed, just before it hits the "w"; a glass tink on the "w"; a lighter, higher tink as it grazes the "?";
    /// then a second, quicker rush as it falls away off the "?" with its speed lines. Cancelling stops the rest
    /// (and cuts a rush still sounding).
    private static func playDropSounds(_ flight: GrainFlight) async {
        let sounds = SoundManager.shared
        /// The rush peaks about this far into its half-second clip, so it's started that much ahead of the moment.
        let airLead = 0.3
        let cues: [(at: Double, play: () -> Void)] = [
            (Double(GrainFlight.impactTime) - airLead, { sounds.playAir(intensity: 1) }),
            (Double(GrainFlight.impactTime), { sounds.play(.tink, volume: 0.32, pitchVariation: 0.02) }),
            (Double(flight.perchTime), { sounds.play(.tink, volume: 0.18, pitchVariation: 0.02, rate: 1.12) }),
            // Off the "?": the rush lands as the speed lines come back (about 0.35 s into the fall) and build.
            (Double(flight.tipTime) + 0.55 - airLead, { sounds.playAir(intensity: 0.7) }),
        ].sorted { $0.at < $1.at }
        let start = Date.now
        for cue in cues {
            let wait = cue.at - Date.now.timeIntervalSince(start)
            if wait > 0 {
                do { try await Task.sleep(for: .seconds(wait)) } catch {
                    sounds.stop([.grainAir])
                    return
                }
            }
            guard !Task.isCancelled, !storyClosed else {
                sounds.stop([.grainAir])
                return
            }
            cue.play()
        }
    }

    /// Continue on the problem slide: the ball stream covers the window, the pillars slide goes in underneath,
    /// and the balls part to reveal it.
    /// Slide 2 into slide 3 on the same sheet of paper: slide 2 drifts down slightly as it fades out, then
    /// "One ambition" scales up gently where it stands and the Mandala builds around it.
    private func flowIntoPillars() {
        let fade = 0.55
        withAnimation(.easeIn(duration: fade)) { leavingProblem = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(fade))
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                slide = 3
                leavingProblem = false
            }
        }
    }

    /// Zoom into the "One ambition" tile, then open the goals picker out of it.
    private func zoomIntoPillar() {
        zoomingIntoPillar = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.85))
            withAnimation(.easeInOut(duration: 0.55)) { slide = 4 }
            zoomingIntoPillar = false
        }
    }

    private func goBack() {
        guard slide > 0, !isBusy else { return }
        dropSounds?.cancel()
        if slide == 1 {
            // Back up the strip; the grain settles back into the greeting as its period.
            withAnimation(.easeInOut(duration: 1.0)) { pan = 0; slide = 0 }
            grainLoose = false
            grainRipe = false
        } else {
            withAnimation(.easeInOut(duration: 0.5)) { slide -= 1 }
        }
    }
}

/// The grain's fall as plain physics, in strip coordinates and seconds, under one constant gravity: dropped from the
/// greeting's period, it drifts a little left and lands on the "w" of "away?", makes one short heavy hop (low
/// restitution, like a brass bead) up onto the "?", grazes across its top and tips off, falling out of view.
private struct GrainFlight: Equatable {
    let start: CGPoint
    /// Resting on the "w", on the "?", and the point where it tips off the "?" (all grain centers).
    let land: CGPoint
    let perch: CGPoint
    let edgeX: CGFloat
    let diameter: CGFloat

    /// Time from release to impact: long enough to follow the whole drop, still clearly falling.
    static let impactTime: CGFloat = 1.35
    static let restitution: CGFloat = 0.2

    /// Finds the "w" and the "?" in the headline from the headline's font metrics.
    init(start: CGPoint, headline: CGRect, diameter: CGFloat) {
        let base = NSFont.systemFont(ofSize: 30)
        let font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: 30) } ?? base
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let baseline = headline.minY + font.ascender
        let radius = diameter * 1.4 / 2
        let questionWidth = width("?")
        self.start = start
        self.land = CGPoint(x: headline.maxX - width("ay?") - width("w") / 2, y: baseline - font.xHeight - radius)
        self.perch = CGPoint(x: headline.maxX - questionWidth * 0.6, y: baseline - font.capHeight - radius)
        self.edgeX = headline.maxX - 1
        self.diameter = diameter
    }

    var gravity: CGFloat { 2 * (land.y - start.y) / (Self.impactTime * Self.impactTime) }
    /// The hop off the "w": up, then down onto the (taller) "?".
    private var hopSpeed: CGFloat { Self.restitution * gravity * Self.impactTime }
    private var hopTime: CGFloat {
        let rise = land.y - perch.y
        return (hopSpeed + sqrt(max(hopSpeed * hopSpeed - 2 * gravity * rise, 0))) / gravity
    }
    /// Carried sideways just enough to come down on the "?".
    private var driftSpeed: CGFloat { (perch.x - land.x) / hopTime }
    /// A tiny graze across the top of the "?".
    private var grazeSpeed: CGFloat {
        let impact = gravity * hopTime - hopSpeed
        return Self.restitution * impact
    }
    private var grazeTime: CGFloat { 2 * grazeSpeed / gravity }
    /// When it comes down on the "?" (the graze).
    var perchTime: CGFloat { Self.impactTime + hopTime }
    /// When it reaches the edge of the "?" and tips over.
    var tipTime: CGFloat { perchTime + max(grazeTime, (edgeX - perch.x) / driftSpeed) }
    /// Long enough to fall a full screen and a bit past the edge.
    var duration: CGFloat { tipTime + sqrt(2 * (land.y - start.y + 260) / gravity) }

    /// Where it is at `t` seconds.
    func position(at t: CGFloat) -> CGPoint {
        if t < Self.impactTime {
            // Down, y ∝ t², easing over toward the "w".
            let share = t / Self.impactTime
            return CGPoint(x: start.x + (land.x - start.x) * share * share, y: start.y + 0.5 * gravity * t * t)
        }
        if t < perchTime {
            let since = t - Self.impactTime
            return CGPoint(x: land.x + driftSpeed * since,
                           y: land.y - (hopSpeed * since - 0.5 * gravity * since * since))
        }
        let x = perch.x + driftSpeed * (t - perchTime)
        if t < perchTime + grazeTime {
            let since = t - perchTime
            return CGPoint(x: x, y: perch.y - (grazeSpeed * since - 0.5 * gravity * since * since))
        }
        if t < tipTime { return CGPoint(x: x, y: perch.y) }
        let falling = t - tipTime
        return CGPoint(x: x, y: perch.y + 0.5 * gravity * falling * falling)
    }

    /// Downward speed as a share of the impact speed (for stretch and speed lines): building on the drop, 0 from
    /// the impact through the hop and the graze, then building again as it tips off the "?" and falls away.
    func fallSpeedShare(at t: CGFloat) -> CGFloat {
        if t < Self.impactTime { return t / Self.impactTime }
        if t < tipTime { return 0 }
        // Measured against a shorter run-up: it leaves the screen within about a second of tipping, so the lines
        // build sooner (from about 0.35 s into the fall) to be seen on the way out.
        return min((t - tipTime) / (Self.impactTime * 0.6), 1)
    }

    /// A quick squash at each landing (the "w", then a lighter one on the "?"), gone within a few frames.
    func squash(at t: CGFloat) -> CGFloat {
        func pulse(_ at: CGFloat) -> CGFloat {
            let since = (t - at) / 0.035
            return exp(-since * since)
        }
        return pulse(Self.impactTime) + 0.35 * pulse(perchTime)
    }
}

/// Pans the opener strip and draws the falling grain from one clock. The grain moves under constant gravity in strip
/// space (so it's always above the headline it lands on); the camera eases down after it without touching that motion.
private struct OpenerCamera: ViewModifier, Animatable {
    var clock: CGFloat
    var pan: CGFloat
    /// How far the camera moves from the greeting to the problem slide.
    let travel: CGFloat
    let grain: GrainFlight?

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(clock, pan) }
        set { clock = newValue.first; pan = newValue.second }
    }

    func body(content: Content) -> some View {
        let offset = max(pan, cameraShare) * travel
        content
            .offset(y: -offset)
            .overlay(alignment: .topLeading) {
                if let grain, clock > 0 {
                    let point = grain.position(at: clock)
                    let screen = CGPoint(x: point.x, y: point.y - offset)
                    let speed = grain.fallSpeedShare(at: clock)
                    let squash = grain.squash(at: clock)
                    let size = grain.diameter * 1.4
                    ZStack {
                        // Speed lines once it's really moving; gone the instant it hits, back as it falls off the "?".
                        if speed > 0.45 {
                            let strength = (speed - 0.45) / 0.55
                            ForEach(0..<3, id: \.self) { index in
                                let length = 8 + 34 * strength * [0.7, 1, 0.55][index]
                                Capsule()
                                    .fill(index == 1 ? GrainUI.honey.opacity(0.55 * strength) : GrainUI.ink.opacity(0.22 * strength))
                                    .frame(width: 1, height: length)
                                    .position(x: screen.x + [-3.5, 0, 3.5][index], y: screen.y - size / 2 - 4 - length / 2)
                            }
                        }
                        GrainBead(ripe: true, diameter: grain.diameter)
                            .rotationEffect(.degrees(Double(clock) * 240))
                            // Stretched by speed on the way down, squashed flat for a moment at impact.
                            .scaleEffect(x: 1 - 0.08 * speed * speed + 0.22 * squash,
                                         y: 1 + 0.12 * speed * speed - 0.28 * squash,
                                         anchor: .bottom)
                            .position(screen)
                    }
                    .allowsHitTesting(false)
                }
            }
    }

    /// The camera's share of its travel: it starts a beat after the drop and eases to rest just after the impact.
    private var cameraShare: CGFloat {
        guard grain != nil else { return 0 }
        let t = min(max((clock - 0.06) / (GrainFlight.impactTime + 0.4), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Positions in the opener strip: the greeting's period and the problem slide's headline.
private struct OpenerAnchorKey: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The little grain the greeting's period turns into. Its own view, so a Grain mascot can take its place later.
struct GrainBead: View {
    /// False: ink, exactly like the period it came from. True: a warm honey grain.
    let ripe: Bool
    let diameter: CGFloat

    var body: some View {
        let size = diameter * (ripe ? 1.4 : 1)
        ZStack {
            Circle()
                .fill(ripe
                      ? AnyShapeStyle(RadialGradient(colors: [GrainUI.cream, GrainUI.honey], center: UnitPoint(x: 0.35, y: 0.3),
                                                     startRadius: 0, endRadius: size * 0.7))
                      : AnyShapeStyle(GrainUI.ink.opacity(0.9)))
            Circle()
                .strokeBorder(GrainUI.ink.opacity(ripe ? 0.35 : 0), lineWidth: 0.8)
            // A highlight, so rolling reads as rolling.
            Circle()
                .fill(Color.white.opacity(ripe ? 0.7 : 0))
                .frame(width: size * 0.26, height: size * 0.26)
                .offset(x: -size * 0.17, y: -size * 0.17)
        }
        .frame(width: size, height: size)
    }
}

/// The pointing hand that taps the first check box: a plain filled silhouette. The fingertip is at `tip` (from the
/// view's top-left), so it can be placed on what it taps; a Grain mascot can replace it later.
struct PointerHand: View {
    static let size = CGSize(width: 30, height: 34)
    static let tip = CGPoint(x: 2, y: 0)
    /// Drawn at this size multiple (sharp at any zoom); `size` and `tip` are at 1.
    var scale: CGFloat = 1

    var body: some View {
        Image(systemName: "hand.point.up.left.fill")
            .font(.system(size: 26 * scale))
            .foregroundStyle(GrainUI.ink.opacity(0.78))
            .frame(width: Self.size.width * scale, height: Self.size.height * scale)
    }
}

/// Shows content laid out at a zoom, rebuilt at each step when the zoom animates (instead of scaling a rendered
/// layer, which blurs text), so everything stays sharp at any zoom.
private struct ZoomLens<Content: View>: View, Animatable {
    var zoom: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { zoom }
        set { zoom = newValue }
    }

    var body: some View { content(zoom) }
}

/// When a slide's animation started, and how long it runs: its progress segment fills over exactly that.
private struct BarClock: Equatable {
    /// The slide it times.
    let slide: Int
    let start: Date
    let duration: Double

    func fill(at date: Date) -> Double { min(max(date.timeIntervalSince(start) / duration, 0), 1) }
}

/// One rounded segment per slide, all in forest green: done segments full; the current one fills in step with its
/// slide's animation, reaching the end as the animation does. Moving on early fills the rest quickly.
private struct SegmentedProgress: View {
    let count: Int
    let current: Int
    /// Bumped on each forward move: only then does the segment just left animate to full.
    let step: Int
    let clock: BarClock?
    /// The clock has run out: the segment is full and the timeline stops.
    let done: Bool

    private func fill(_ index: Int, at date: Date) -> Double {
        if index != current { return index < current ? 1 : 0 }
        guard let clock, clock.slide == current else { return 0 }
        return done ? 1 : clock.fill(at: date)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: clock == nil || done)) { context in
            HStack(spacing: 6) {
                ForEach(0..<count, id: \.self) { index in
                    let fill = fill(index, at: context.date)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(GrainUI.ink.opacity(0.10))
                            Capsule()
                                .fill(GrainUI.forest)
                                .frame(width: max(proxy.size.width * fill, fill > 0 ? 4.5 : 0))
                        }
                    }
                    .frame(height: 4.5)
                }
            }
            // Only a forward move animates (the left segment filling the rest of the way), whatever else is
            // animating at the time: the slides' own transitions never carry the bar along.
            .animation(.easeOut(duration: 0.35), value: step)
        }
        .transaction { $0.animation = nil }
        .accessibilityElement()
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

private struct WelcomeSlide: View {
    /// The opener's progress (see `Cutscene.introStage`).
    let stage: Int
    /// The period has come loose as a falling grain (the strip draws it from here on).
    let periodLoose: Bool

    var body: some View {
        VStack(spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("Welcome to Grain")
                    .font(.system(size: 76, weight: .regular, design: .serif))
                    .tracking(-0.5)
                    .lineLimit(1)
                    .fixedSize()
                // The period, drawn as a dot sitting on the baseline, so it can come loose as a grain.
                Circle()
                    .fill(GrainUI.ink.opacity(0.9))
                    .frame(width: 11, height: 11)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                    .opacity(periodLoose ? 0 : 1)
                    .anchorPreference(key: OpenerAnchorKey.self, value: .bounds) { ["period": $0] }
            }
            .foregroundStyle(GrainUI.ink.opacity(0.9))
            .opacity(stage >= 1 ? 1 : 0)
            .offset(y: stage >= 1 ? 0 : 12)
            .blur(radius: stage >= 1 ? 0 : 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Welcome to Grain.")
            Text("A calm desk jar for the goals you actually finish.")
                .font(.system(size: 17))
                .foregroundStyle(GrainUI.ink.opacity(0.58))
                .multilineTextAlignment(.center)
                .opacity(stage >= 2 ? 1 : 0)
                .offset(y: stage >= 2 ? 0 : 8)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Slide 2: resolutions fade, one goal splits into daily habits, the jar fills

/// A slow, choreographed story:
/// 1. Under "Do you find your goals slipping away?", a scatter of New Year's resolutions appears around a January
///    calendar, and its days get crossed off, slowly at first, then faster and faster.
/// 2. Around Jan 14 the resolutions drift, shrink and vanish; "Grain helps you set goals you can keep", and the calendar goes.
/// 3. One big goal appears and splits: into three weeks, then into small daily habits, each with a check box, as
///    the view zooms out to the whole grid.
/// 4. The view eases in on the first check box; a finger taps it, and its ball arcs into the jar's open mouth.
/// 5. The other habits tick off one by one, their balls following it in, until the jar is full.
/// It then waits: Continue moves on (with a stream of task balls). Replay starts it over.
private struct ProblemSlide: View {
    /// Its two slides: the January calendar ending on "Grain helps you set goals you can keep", then the one goal broken
    /// into nibbles that fill the jar.
    enum Phase { case focus, nibbles }

    /// Which slide it's playing; nil while it's not on screen (it also sits below the greeting, out of view).
    let phase: Phase?
    /// A phase is starting (or starting over), running `duration` seconds: the progress bar times itself to it.
    var onPlay: (Phase, Double) -> Void = { _, _ in }

    @State private var run = 0
    @State private var resolutionsShown = false
    /// Each resolution, gone: they give up one at a time as January wears on.
    @State private var resolutionGone = Array(repeating: false, count: 6)
    /// The pops of balls landing in the jar, still to come (cancelled with the sequence).
    @State private var landingSounds: [Task<Void, Never>] = []
    /// The whole sequence has played: only now does Replay show.
    @State private var finished = false
    @State private var calendarShown = false
    @State private var calendarGone = false
    /// Which January days have their X.
    @State private var crossed = Array(repeating: false, count: 31)
    @State private var oneGoalShown = false
    /// When Jan 21's X came loose (nil: still drawn on as usual), and whether it has fallen out of sight.
    @State private var xSlip: Date?
    @State private var xGone = false
    /// -1 hidden, 0 one big goal, 1 three weeks, 2 nine daily habits.
    @State private var split = -1
    @State private var jarShown = false
    @State private var zoom: CGFloat = 1
    @State private var zoomAnchor: UnitPoint = .center
    /// 0 hidden, 1 resting on the first check box, 2 pressing, 3 lifted away.
    @State private var finger = 0
    @State private var checked = Array(repeating: false, count: 9)
    /// Each ball's flight from its check box into the jar, 0…1.
    @State private var flight = Array(repeating: CGFloat(0), count: 9)
    @State private var landed = 0

    private static let canvas = CGSize(width: 640, height: 400)

    // The calendar: January laid out Monday first (the coming January starts on a Friday), centered among the
    // resolutions.
    private static let calendarCenter = CGPoint(x: 320, y: 194)
    private static let calendarFirstWeekday = 4  // Mon = 0
    private static let dayCell = CGSize(width: 27, height: 22)
    private static let calendarCard = CGSize(width: 7 * 27 + 26, height: 5 * 22 + 62)
    /// The days that get crossed off: Jan 1 to Jan 21, where it runs out of steam (the rest of the month stays
    /// blank).
    private static let crossedDays = 21
    /// The pause after each day's X: half a second at first, gently quicker each day (8% shorter) to a top speed of
    /// 0.26 s, held a few days, then slowing as the resolutions give up (12% longer each day from Jan 13) until it
    /// stops on Jan 21.
    private static let crossIntervals: [Double] = (0..<crossedDays).map { day in
        if day > 12 { return 0.26 * pow(1.12, Double(day - 12)) }
        return max(0.26, 0.5 * pow(0.92, Double(day)))
    }
    /// The pencil's pace for each X: 1 at the top speed, down toward 0 at half a second a day or slower.
    private static func crossPace(_ day: Int) -> Double { (0.5 - crossIntervals[day]) / (0.5 - 0.26) }
    /// The day (0-based) each resolution gives up, in order: Get fit on Jan 7, then every other day to Wake up
    /// early on Jan 17, as the crossing slows (so they're all gone as Jan 21 gets its X).
    private static let resolutionQuitDays = [6, 8, 10, 12, 14, 16]
    /// After the last X: its stroke drawing (0.32 s), then a brief beat before it comes loose.
    private static let lastCrossHold = 0.32 + 0.25
    /// How long each resolution takes to vanish.
    private static let resolutionFade = 1.0
    private static let crossRed = Color(red: 0.71, green: 0.30, blue: 0.24)
    /// The resolutions give up when this day (0-based) is crossed off: Jan 14.
    private static let resolutionsQuitDay = 13

    /// The whole sequence, from the first pause to the last ball landing and Replay's arrival.
    /// The calendar slide, from the first pause to "Grain helps you set goals you can keep" settling in (as Jan 21's X falls
    /// away: it swings free, then the line fades in while it tumbles off).
    static let focusDuration = 0.4 + 1.8 + crossIntervals.dropLast().reduce(0, +) + lastCrossHold
        + FallingCross.release + captionLead + max(0.6, FallingCross.fallDuration - captionLead)
    /// How long after the X lets go the line begins to fade in.
    private static let captionLead = 0.15
    /// The nibbles slide, from its first pause to the last ball landing and Replay's arrival; it opens a little
    /// later when the calendar is still there to fade away first.
    static func nibblesDuration(fromCalendar: Bool) -> Double {
        (fromCalendar ? 0.6 + 0.7 : 0.3) + 1.7 + 1.8 + 2.5 + 1.3 + 0.8 + 0.18 + 0.4 + 1.9 + 8 * 0.34 + 1.4
    }
    private static let resolutions: [(title: String, at: CGPoint, tilt: Double)] = [
        ("Get fit", CGPoint(x: 110, y: 70), -4), ("Run a marathon", CGPoint(x: 520, y: 62), 3),
        ("Read more", CGPoint(x: 92, y: 200), 2), ("Learn a language", CGPoint(x: 540, y: 196), -3),
        ("Save money", CGPoint(x: 168, y: 320), 3), ("Wake up early", CGPoint(x: 474, y: 326), -2),
    ]
    private static let columnXs: [CGFloat] = [170, 320, 470]
    private static let rowYs: [CGFloat] = [118, 158, 198]
    private static let cellSize = CGSize(width: 136, height: 32)
    private static let blockY: CGFloat = 158
    private static let blockHeight: CGFloat = 112
    private static let days = ["Mon", "Wed", "Fri"]
    private static let captions = ["Set one big goal", "Split into weeks", "Broken into nibbles"]
    private static let jarCenter = CGPoint(x: 320, y: 336)
    private static let jarSize = CGSize(width: 100, height: 116)
    /// Just above the jar's open neck: every ball passes through here.
    private static let mouth = CGPoint(x: 320, y: jarCenter.y - jarSize.height / 2 + jarSize.height * 0.13 - 7)
    /// Where each ball comes to rest: a row of five on the bottom, four on top of them.
    private static let slots: [CGPoint] = {
        let bottom = jarCenter.y + jarSize.height / 2 - 11
        return (0..<5).map { CGPoint(x: 292 + CGFloat($0) * 14, y: bottom) }
            + (0..<4).map { CGPoint(x: 299 + CGFloat($0) * 14, y: bottom - 12) }
    }()
    private static let ballColors: [Color] = [GrainUI.honey, GrainUI.forest, GrainUI.terracotta]
    private static let flightCurve = Animation.timingCurve(0.35, 0, 0.7, 1, duration: 0.95)
    private static let tapZoom: CGFloat = 1.7

    private static func checkbox(_ index: Int) -> CGPoint {
        CGPoint(x: columnXs[index / 3] - cellSize.width / 2 + 16, y: rowYs[index % 3])
    }

    /// The point zooming holds still, so the first check box ends up left of center with room for the finger:
    /// anchor = (target - scale × point) / (1 - scale).
    private static var tapAnchor: UnitPoint {
        let target = CGPoint(x: 250, y: 200), point = checkbox(0)
        return UnitPoint(x: (target.x - tapZoom * point.x) / (1 - tapZoom) / canvas.width,
                         y: (target.y - tapZoom * point.y) / (1 - tapZoom) / canvas.height)
    }

    /// The piece a habit belongs to at the current split: the whole block, its week, or its own cell.
    private func pieceRect(_ index: Int) -> CGRect {
        switch split {
        case ..<1:
            let width = Self.cellSize.width * 3 + 14 * 2
            return CGRect(x: 320 - width / 2, y: Self.blockY - Self.blockHeight / 2, width: width, height: Self.blockHeight)
        case 1:
            return CGRect(x: Self.columnXs[index / 3] - Self.cellSize.width / 2, y: Self.blockY - Self.blockHeight / 2,
                          width: Self.cellSize.width, height: Self.blockHeight)
        default:
            return CGRect(x: Self.columnXs[index / 3] - Self.cellSize.width / 2, y: Self.rowYs[index % 3] - Self.cellSize.height / 2,
                          width: Self.cellSize.width, height: Self.cellSize.height)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("Do you find your goals slipping away?")
                .font(.system(size: 30, weight: .regular, design: .serif))
                .foregroundStyle(GrainUI.ink)
                .multilineTextAlignment(.center)
                .anchorPreference(key: OpenerAnchorKey.self, value: .bounds) { ["headline": $0] }
                // Stays on top of the zoomed grid, on a soft parchment backing.
                .background {
                    // The same paper, grain and all, feathered at its edges (no smooth patch behind the words).
                    GrainUI.parchment
                        .overlay { PaperGrain() }
                        .padding(-16)
                        .mask { Rectangle().blur(radius: 10) }
                }
                .zIndex(1)
            // Laid out afresh at each step of the zoom (not a scaled snapshot), so text and lines stay sharp.
            // Unclipped: the zoom runs out to the window edges.
            ZoomLens(zoom: zoom) { z in canvas(z) }
                .frame(width: Self.canvas.width, height: Self.canvas.height)
                .overlay(alignment: .topTrailing) {
                    Button {
                        SoundManager.shared.stop([.slideWhoosh])
                        run += 1
                    } label: {
                        Label("Replay", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11.5))
                            .foregroundStyle(GrainUI.ink.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                    .opacity(finished ? 1 : 0)
                    .allowsHitTesting(finished)
                    .animation(.easeOut(duration: 0.5), value: finished)
                    .help("Play the animation again")
                }
        }
        .frame(maxWidth: .infinity)
        .task(id: phase.map { ($0 == .focus ? 0 : 1) + 2 * run } ?? -1) {
            if let phase { await play(phase) } else { reset() }
        }
        .onDisappear {
            landingSounds.forEach { $0.cancel() }
            landingSounds = []
            SoundManager.shared.stop(SoundEffect.pencils + [.tink])
        }
    }

    /// A small January card: the month, the weekday letters and days 1 to 31, each crossed off with a red X
    /// whose two strokes (top left to bottom right, bottom left to top right) draw at the same time.
    private func calendar(_ z: CGFloat) -> some View {
        let card = RoundedRectangle(cornerRadius: 12 * z, style: .continuous)
        let cell = CGSize(width: Self.dayCell.width * z, height: Self.dayCell.height * z)
        return VStack(spacing: 0) {
            Text("January")
                .font(.system(size: 15 * z, weight: .regular, design: .serif))
                .foregroundStyle(GrainUI.ink.opacity(0.85))
                .padding(.top, 12 * z)
                .padding(.bottom, 8 * z)
            HStack(spacing: 0) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    Text(letter)
                        .font(.system(size: 9 * z, weight: .semibold, design: .rounded))
                        .foregroundStyle(GrainUI.ink.opacity(0.4))
                        .frame(width: cell.width)
                }
            }
            .padding(.bottom, 4 * z)
            ZStack(alignment: .topLeading) {
                ForEach(0..<31, id: \.self) { day in
                    let slot = day + Self.calendarFirstWeekday
                    let loose = day == Self.crossedDays - 1 && xSlip != nil
                    ZStack {
                        // Jan 21, uncovered: the day kept, in forest green.
                        Text("\(day + 1)")
                            .font(.system(size: 10.5 * z, weight: loose ? .semibold : .medium).monospacedDigit())
                            .foregroundStyle(loose ? GrainUI.forest : GrainUI.ink.opacity(crossed[day] ? 0.35 : 0.72))
                            .animation(.easeOut(duration: 0.4), value: loose)
                        if loose {
                            if let xSlip, !xGone {
                                FallingCross(start: xSlip, cell: cell, z: z, color: Self.crossRed.opacity(0.85))
                            }
                        } else {
                        let inset = CGSize(width: 7 * z, height: 4.5 * z)
                        let stroke = StrokeStyle(lineWidth: 1.6 * z, lineCap: .round)
                        Path { path in
                            path.move(to: CGPoint(x: inset.width, y: inset.height))
                            path.addLine(to: CGPoint(x: cell.width - inset.width, y: cell.height - inset.height))
                        }
                        .trim(from: 0, to: crossed[day] ? 1 : 0)
                        .stroke(Self.crossRed.opacity(0.85), style: stroke)
                        Path { path in
                            path.move(to: CGPoint(x: inset.width, y: cell.height - inset.height))
                            path.addLine(to: CGPoint(x: cell.width - inset.width, y: inset.height))
                        }
                        .trim(from: 0, to: crossed[day] ? 1 : 0)
                        .stroke(Self.crossRed.opacity(0.85), style: stroke)
                        }
                    }
                    .frame(width: cell.width, height: cell.height)
                    .offset(x: CGFloat(slot % 7) * cell.width, y: CGFloat(slot / 7) * cell.height)
                }
            }
            .frame(width: cell.width * 7, height: cell.height * 5, alignment: .topLeading)
            .padding(.bottom, 12 * z)
        }
        .frame(width: Self.calendarCard.width * z)
        .background {
            card.fill(Color(red: 0.99, green: 0.975, blue: 0.945))
                .overlay { card.strokeBorder(GrainUI.ink.opacity(0.12), lineWidth: 0.6) }
                .shadow(color: .black.opacity(0.06), radius: 6 * z, y: 2 * z)
        }
    }

    /// A canvas point as seen at zoom `z` about the current zoom anchor (what `scaleEffect` would show).
    private func at(_ point: CGPoint, _ z: CGFloat) -> CGPoint {
        let anchor = CGPoint(x: zoomAnchor.x * Self.canvas.width, y: zoomAnchor.y * Self.canvas.height)
        return CGPoint(x: anchor.x + (point.x - anchor.x) * z, y: anchor.y + (point.y - anchor.y) * z)
    }

    /// Everything on the canvas, drawn at zoom `z`: positions, sizes, fonts and strokes all scaled for real.
    private func canvas(_ z: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // 1 and 2: the resolutions.
            ForEach(Array(Self.resolutions.enumerated()), id: \.offset) { index, resolution in
                let drift = CGSize(width: (resolution.at.x - 320) * 0.18 * z, height: (resolution.at.y - 200) * 0.18 * z)
                let card = RoundedRectangle(cornerRadius: 9 * z, style: .continuous)
                Text(resolution.title)
                    .font(.system(size: 13.5 * z, weight: .medium))
                    .foregroundStyle(GrainUI.ink.opacity(0.72))
                    .fixedSize()
                    .padding(.horizontal, 13 * z)
                    .padding(.vertical, 8 * z)
                    .background {
                        card.fill(Color.white.opacity(0.6))
                            .overlay { card.strokeBorder(GrainUI.ink.opacity(0.12), lineWidth: 0.5) }
                            .shadow(color: .black.opacity(0.06), radius: 5 * z, y: 2 * z)
                    }
                    .rotationEffect(.degrees(resolution.tilt))
                    .scaleEffect(resolutionGone[index] ? 0.35 : (resolutionsShown ? 1 : 0.9))
                    .blur(radius: resolutionGone[index] ? 3 : 0)
                    .opacity(resolutionGone[index] ? 0 : (resolutionsShown ? 1 : 0))
                    .offset(resolutionGone[index] ? drift : .zero)
                    .position(at(resolution.at, z))
                    .animation(.easeOut(duration: 0.6).delay(0.18 * Double(index)), value: resolutionsShown)
            }

            // 1 and 2: January, crossed off day by day; then the one line that answers it.
            calendar(z)
                .opacity(calendarShown && !calendarGone ? 1 : 0)
                .scaleEffect(calendarShown ? (calendarGone ? 0.97 : 1) : 0.96)
                .position(at(Self.calendarCenter, z))
            Text("Grain helps you set goals you can keep")
                .font(.system(size: 17 * z, weight: .regular, design: .serif))
                .foregroundStyle(GrainUI.forest)
                .fixedSize()
                .opacity(oneGoalShown && !calendarGone ? 1 : 0)
                .offset(y: oneGoalShown ? 0 : 5 * z)
                .position(at(CGPoint(x: 320, y: Self.calendarCenter.y + Self.calendarCard.height / 2 + 26), z))

            // 3: one big goal splitting into weeks, then daily habits. Nine pieces share one block, then a week each.
            ForEach(Self.captions.indices, id: \.self) { index in
                Text(Self.captions[index])
                    .font(.system(size: 11 * z, weight: .semibold, design: .rounded))
                    .tracking(0.6 * z)
                    .foregroundStyle(GrainUI.honey)
                    .fixedSize()
                    .opacity(split == index ? 1 : 0)
                    .position(at(CGPoint(x: 320, y: 64), z))
            }
            ForEach(0..<9, id: \.self) { index in
                let rect = pieceRect(index)
                let shape = RoundedRectangle(cornerRadius: (split >= 2 ? 7 : 12) * z, style: .continuous)
                shape.fill(Color(red: 0.99, green: 0.975, blue: 0.945))
                    .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.13), lineWidth: 0.6) }
                    .overlay(alignment: .leading) { habitCell(index, z).opacity(split >= 2 ? 1 : 0) }
                    .frame(width: rect.width * z, height: rect.height * z)
                    .position(at(CGPoint(x: rect.midX, y: rect.midY), z))
                    .opacity(split >= 0 ? 1 : 0)
            }
            Text("Get fit")
                .font(.system(size: 22 * z, weight: .regular, design: .serif))
                .foregroundStyle(GrainUI.ink.opacity(0.85))
                .fixedSize()
                .opacity(split == 0 ? 1 : 0)
                .position(at(CGPoint(x: 320, y: Self.blockY), z))
            ForEach(0..<3, id: \.self) { week in
                Text("Week \(week + 1)")
                    .font(.system(size: 13 * z, weight: .medium, design: .rounded))
                    .foregroundStyle(GrainUI.ink.opacity(0.7))
                    .fixedSize()
                    .opacity(split == 1 ? 1 : 0)
                    .position(at(CGPoint(x: Self.columnXs[week], y: Self.blockY), z))
            }

            // 4 and 5: the jar (open at the top), and the balls arcing into it.
            ZStack {
                JarOutline(closed: true)
                    .fill(GrainUI.honey.opacity(0.22))
                    .mask(alignment: .bottom) {
                        Rectangle().frame(height: Self.jarSize.height * z * 0.62 * CGFloat(landed) / 9)
                    }
                JarOutline(closed: false)
                    .stroke(GrainUI.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.6 * z, lineCap: .round, lineJoin: .round))
            }
            .frame(width: Self.jarSize.width * z, height: Self.jarSize.height * z)
            .opacity(jarShown ? 1 : 0)  // drawn throughout; the zoom carries it off screen on its own
            .offset(y: jarShown ? 0 : 10 * z)
            .position(at(Self.jarCenter, z))

            ForEach(0..<9, id: \.self) { index in
                Circle()
                    .fill(Self.ballColors[index % 3])
                    .overlay { Circle().strokeBorder(GrainUI.ink.opacity(0.2), lineWidth: 0.5) }
                    .frame(width: 12 * z, height: 12 * z)
                    .scaleEffect(checked[index] ? 1 : 0.01)
                    .opacity(checked[index] ? 1 : 0)
                    .modifier(BallFlight(progress: flight[index], start: at(Self.checkbox(index), z),
                                         mouth: at(Self.mouth, z), slot: at(Self.slots[index], z), lift: 80 * z))
            }

            let tip = at(Self.checkbox(0), z)
            PointerHand(scale: z)
                .scaleEffect(finger == 2 ? 0.9 : 1, anchor: UnitPoint(x: PointerHand.tip.x / PointerHand.size.width, y: 0))
                .opacity(finger == 1 || finger == 2 ? 1 : 0)
                .position(x: tip.x + (-PointerHand.tip.x + PointerHand.size.width / 2 + (finger == 0 ? 26 : 0)) * z,
                          y: tip.y + (3 - PointerHand.tip.y + PointerHand.size.height / 2
                                      + (finger == 0 ? 34 : (finger == 3 ? 16 : 0))) * z)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A January calendar gets crossed off day by day as vague resolutions fade away. Grain helps you set goals you can keep. One big goal splits into weeks, then small daily habits with check boxes. Each ticked habit drops a ball into a jar until it fills.")
    }

    /// A daily habit at zoom `z`: check box, day, and the habit itself, struck through once it's done.
    private func habitCell(_ index: Int, _ z: CGFloat) -> some View {
        HStack(spacing: 7 * z) {
            let box = RoundedRectangle(cornerRadius: 3 * z, style: .continuous)
            ZStack {
                box.fill(checked[index] ? GrainUI.forest : Color.clear)
                box.strokeBorder(checked[index] ? GrainUI.forest : GrainUI.ink.opacity(0.35), lineWidth: 1 * z)
                if checked[index] {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7 * z, weight: .bold))
                        .foregroundStyle(GrainUI.parchment)
                }
            }
            .frame(width: 12 * z, height: 12 * z)
            Text(Self.days[index % 3])
                .font(.system(size: 10.5 * z, weight: .medium, design: .rounded))
                .foregroundStyle(GrainUI.ink.opacity(0.42))
                .fixedSize()
                .frame(width: 28 * z, alignment: .leading)  // one column, so every "Run 5 min" lines up
            // Done looks like done in the app: muted and struck through.
            Text("Run 5 min")
                .font(.system(size: 11.5 * z, weight: .medium))
                .foregroundStyle(GrainUI.ink.opacity(checked[index] ? 0.42 : 0.8))
                .strikethrough(checked[index], color: GrainUI.ink.opacity(0.35))
                .fixedSize()
        }
        .padding(.leading, 10 * z)
        .animation(.easeOut(duration: 0.4).delay(0.25 + 0.05 * Double(index)), value: split >= 2)
    }

    private func reset() {
        resetStory()
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            resolutionsShown = false; resolutionGone = Array(repeating: false, count: 6)
            calendarShown = false; calendarGone = false; crossed = Array(repeating: false, count: 31); oneGoalShown = false
            xSlip = nil; xGone = false
        }
    }

    /// Clears the nibbles story (and its pending sounds), leaving the calendar as it is.
    private func resetStory() {
        landingSounds.forEach { $0.cancel() }
        landingSounds = []
        SoundManager.shared.stop(SoundEffect.pencils + [.tink, .grainAir])
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            finished = false; split = -1; jarShown = false; zoom = 1
            zoomAnchor = .center; finger = 0; checked = Array(repeating: false, count: 9)
            flight = Array(repeating: 0, count: 9); landed = 0
        }
    }

    /// Runs the current phase's beats. Cancelled (and stopped) when the slide changes or Replay restarts it.
    private func play(_ phase: Phase) async {
        switch phase {
        case .focus: await playFocus()
        case .nibbles: await playNibbles()
        }
    }

    /// The calendar slide: the resolutions around January, the days crossed off, the resolutions giving up one by
    /// one, then "Grain helps you set goals you can keep". It holds there.
    private func playFocus() async {
        reset()
        onPlay(.focus, Self.focusDuration)
        #if DEBUG
        let started = Date.now
        // The last resolution has finished fading by the time Jan 21 gets its X.
        assert(Self.crossIntervals[Self.resolutionQuitDays.last!..<(Self.crossedDays - 1)].reduce(0, +) >= Self.resolutionFade,
               "the resolutions would still be fading when the crossing stops")
        #endif
        // 1: the resolutions, one by one, around January; a readable pause, then the days get crossed off, slowly
        // at first and faster and faster.
        guard await pause(0.4) else { return }
        resolutionsShown = true
        withAnimation(.easeOut(duration: 0.6).delay(0.5)) { calendarShown = true }
        guard await pause(1.8) else { return }
        for day in 0..<Self.crossedDays {
            let interval = Self.crossIntervals[day]
            withAnimation(.easeOut(duration: min(0.32, interval * 1.3))) { crossed[day] = true }
            if !Cutscene.storyClosed { SoundManager.shared.playPencil(pace: Self.crossPace(day)) }
            // 2: one by one through the middle of the month, the resolutions drift, shrink and vanish.
            if let index = Self.resolutionQuitDays.firstIndex(of: day) {
                withAnimation(.easeInOut(duration: Self.resolutionFade)) { resolutionGone[index] = true }
            }
            // (After Jan 21 it stops: straight on to the answer once that X is drawn.)
            guard await pause(day == Self.crossedDays - 1 ? Self.lastCrossHold : interval) else { return }
        }
        // Jan 21's X comes loose at one corner, swings, lets go and tumbles away, leaving the 21 standing; the line
        // that answers it fades in as it falls.
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { xSlip = .now }
        guard await pause(FallingCross.release + Self.captionLead) else { return }
        withAnimation(.easeOut(duration: 0.6)) { oneGoalShown = true }
        guard await pause(max(0.6, FallingCross.fallDuration - Self.captionLead)) else { return }
        withTransaction(instant) { xGone = true }
        #if DEBUG
        assert(abs(Date.now.timeIntervalSince(started) - Self.focusDuration) < 1.0, "ProblemSlide.focusDuration is out of step")
        #endif
    }

    /// The nibbles slide: the calendar (if it's still up) fades away, then one big goal splits into weeks and
    /// daily nibbles, the first is ticked with a tap, and every ball lands in the jar. Then Replay is offered.
    private func playNibbles() async {
        let fromCalendar = calendarShown && !calendarGone
        onPlay(.nibbles, Self.nibblesDuration(fromCalendar: fromCalendar))
        #if DEBUG
        let started = Date.now
        #endif
        resetStory()
        if fromCalendar {
            // Everything of slide 2 goes together: the calendar, and any resolutions still up (Continue can come
            // before they've all given up), so none lingers behind the weeks.
            withAnimation(.easeInOut(duration: 0.6)) {
                calendarGone = true
                resolutionGone = Array(repeating: true, count: Self.resolutions.count)
            }
            guard await pause(0.6) else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                // Out of the picture for good (Back restores them), Jan 21's X too if it was still swinging or
                // falling: its frame clock stops.
                resolutionsShown = false
                xGone = true
            }
            guard await pause(0.7) else { return }
        } else {
            // Back from the Mandala, or Replay: straight into the story, the calendar out of the way.
            reset()
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { calendarShown = true; calendarGone = true }
            guard await pause(0.3) else { return }
        }
        // 3: one big goal, held close, then split into weeks and daily habits as the view pulls back.
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { zoomAnchor = UnitPoint(x: 0.5, y: Self.blockY / Self.canvas.height); zoom = 1.2 }
        withAnimation(.easeOut(duration: 0.7)) { split = 0 }
        guard await pause(1.7) else { return }
        withAnimation(.spring(duration: 0.9, bounce: 0.15)) { split = 1 }
        guard await pause(1.8) else { return }
        withAnimation(.spring(duration: 1.0, bounce: 0.12)) { split = 2 }
        withAnimation(.easeInOut(duration: 1.2)) { zoom = 1 }
        withAnimation(.easeOut(duration: 0.8).delay(0.9)) { jarShown = true }
        guard await pause(2.5) else { return }
        // 4: ease in on the first check box; the finger taps it; its ball arcs into the jar.
        withTransaction(instant) { zoomAnchor = Self.tapAnchor }
        withAnimation(.easeInOut(duration: 1.1)) { zoom = Self.tapZoom }
        guard await pause(1.3) else { return }
        withAnimation(.easeOut(duration: 0.5)) { finger = 1 }
        guard await pause(0.8) else { return }
        withAnimation(.easeInOut(duration: 0.14)) { finger = 2 }
        guard await pause(0.18) else { return }
        withAnimation(.spring(duration: 0.35, bounce: 0.5)) { checked[0] = true }
        withAnimation(.easeOut(duration: 0.4)) { finger = 3 }
        guard await pause(0.4) else { return }
        withAnimation(.easeInOut(duration: 1.2)) { zoom = 1 }
        withAnimation(Self.flightCurve.delay(0.3)) { flight[0] = 1 }
        withAnimation(.easeOut(duration: 0.4).delay(1.2)) { landed = 1 }
        clinkAtNeck(after: 0.3 + Self.neckTime)
        popOnLanding(0, after: 0.3 + 0.95)
        guard await pause(1.9) else { return }
        // 5: the rest tick off, and their balls follow it in.
        for index in 1..<9 {
            withAnimation(.spring(duration: 0.3, bounce: 0.4)) { checked[index] = true }
            withAnimation(Self.flightCurve.delay(0.15)) { flight[index] = 1 }
            withAnimation(.easeOut(duration: 0.4).delay(1.05)) { landed = index + 1 }
            clinkAtNeck(after: 0.15 + Self.neckTime)
            popOnLanding(index, after: 0.15 + 0.95)
            guard await pause(0.34) else { return }
        }
        // The last ball lands about 1.2 s after its tick; then Replay is offered.
        guard await pause(1.4) else { return }
        finished = true
        #if DEBUG
        // The progress bar is timed to `duration`: it must match the pauses above.
        assert(abs(Date.now.timeIntervalSince(started) - Self.nibblesDuration(fromCalendar: fromCalendar)) < 1.5,
               "ProblemSlide.nibblesDuration is out of step")
        #endif
    }

    /// A soft glass tink as ball `index` lands in the jar, `delay` seconds from now. Each one a little higher than
    /// the last, like a glass filling with water (from a touch below the usual pitch to about a fifth above).
    /// Quiet, and spaced out (landings closer than 0.12 s share one pop), so a run of landings never clatters.
    /// Cancelled with the sequence (Replay, Back, Continue, Skip). Silent when muted (SoundManager's own rule).
    private func popOnLanding(_ index: Int, after delay: Double) {
        landingSounds.append(Task { @MainActor in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard Date.now.timeIntervalSince(ProblemSlide.lastPop) > 0.12 else { return }
            ProblemSlide.lastPop = .now
            guard !Cutscene.storyClosed else { return }
            SoundManager.shared.play(.tink, volume: 0.3, rate: 0.94 + 0.065 * Float(index))
        })
    }
    private static var lastPop: Date = .distantPast

    /// When, into its 0.95 s flight, a ball passes the jar's neck: where `BallFlight`'s arc (the first 80% of its
    /// progress) meets the mouth, on the flight's timing curve.
    private static let neckTime: Double = {
        // The curve's progress at time x, inverted by bisection: (0.35, 0) and (0.7, 1) control points.
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t }
        var low = 0.0, high = 1.0
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if bezier(mid, 0, 1) < 0.8 { low = mid } else { high = mid }  // the parameter where progress = 0.8
        }
        return bezier(low, 0.35, 0.7) * 0.95
    }()

    /// A softer, higher glass clink as a ball passes the jar's neck on its way in, `delay` seconds from now: under
    /// the landing tink that follows, and never closer than 0.1 s to another clink.
    private func clinkAtNeck(after delay: Double) {
        landingSounds.append(Task { @MainActor in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Cutscene.storyClosed, Date.now.timeIntervalSince(ProblemSlide.lastClink) > 0.1 else { return }
            ProblemSlide.lastClink = .now
            SoundManager.shared.play(.tink, volume: 0.13, pitchVariation: 0.02, rate: 1.3)
        })
    }
    private static var lastClink: Date = .distantPast

    /// Waits, reporting false if the animation was cancelled meanwhile.
    private func pause(_ seconds: Double) async -> Bool {
        do { try await Task.sleep(for: .seconds(seconds)) } catch { return false }
        return !Task.isCancelled
    }
}

/// Jan 21's X coming loose: it hangs from its top-right corner and swings as a damped pendulum
/// (θ'' = -(g/L) sin θ - b θ'), then lets go after one and a half swings and falls as a rigid body under the same
/// gravity, keeping the swing's momentum and spin, fading out below the calendar card. One clock from `start`,
/// drawn every frame.
private struct FallingCross: View {
    let start: Date
    /// The day cell it sits in (already zoomed), and the zoom.
    let cell: CGSize
    let z: CGFloat
    let color: Color

    // In the cell's own unzoomed points (27 x 22): the X's corners sit 7 in from the sides and 4.5 from top and
    // bottom; it hangs from the top-right one.
    private static let size = CGSize(width: 27, height: 22)
    private static let inset = CGSize(width: 7, height: 4.5)
    private static let pivot = CGPoint(x: size.width - inset.width, y: inset.height)
    private static let center = CGPoint(x: size.width / 2, y: size.height / 2)
    /// From the pivot to the X's center (its center of mass).
    private static let length = Double(hypot(center.x - pivot.x, center.y - pivot.y))
    /// The starting angle from hanging straight down (positive toward +x): the center is down and to the left.
    private static let theta0 = Double(atan2(center.x - pivot.x, center.y - pivot.y))
    /// √(g/L): a swing of about 0.74 s. Gravity follows from it, so the fall matches the swing.
    private static let naturalFrequency: Double = 8.5
    private static let damping: Double = 2.6
    private static let gravity = naturalFrequency * naturalFrequency * length
    private static let step = 1.0 / 600

    /// The swing, sampled every `step` until it lets go: as it passes straight down for the third time (a swing
    /// and a half), moving sideways with a little spin.
    private static let swing: [(theta: Double, omega: Double)] = {
        var theta = theta0, omega = 0.0, samples = [(theta, omega)], crossings = 0
        while crossings < 3, samples.count < 6000 {
            let previous = theta
            omega += (-(naturalFrequency * naturalFrequency) * sin(theta) - damping * omega) * step
            theta += omega * step
            samples.append((theta, omega))
            if (previous < 0) != (theta < 0) { crossings += 1 }
        }
        return samples
    }()
    /// Seconds from coming loose to letting go.
    static let release = Double(swing.count - 1) * step
    /// How far below the cell's top the card ends (the row below, then the card's bottom padding), and how far past
    /// that it falls before it's gone.
    private static let cardBottom = Double(size.height * 2 + 12)
    private static let fadeDistance: Double = 34
    /// Seconds from letting go to fully faded out.
    static let fallDuration: Double = {
        let (theta, omega) = swing[swing.count - 1]
        let y0 = pivot.y + length * cos(theta), vy = -length * omega * sin(theta)
        let target = cardBottom + fadeDistance - y0
        // y0 + vy t + g t² / 2 = target
        return (-vy + sqrt(vy * vy + 2 * gravity * target)) / gravity
    }()

    /// Where its center is, how far it has turned from where it was drawn, and how visible it is, `t` seconds in.
    private static func state(at t: Double) -> (center: CGPoint, turn: Double, opacity: Double) {
        if t < release {
            let (theta, _) = swing[min(Int(t / step), swing.count - 1)]
            return (CGPoint(x: pivot.x + length * sin(theta), y: pivot.y + length * cos(theta)), theta - theta0, 1)
        }
        let (theta, omega) = swing[swing.count - 1]
        let fall = t - release
        let x0 = pivot.x + length * sin(theta), y0 = pivot.y + length * cos(theta)
        let vx = length * omega * cos(theta), vy = -length * omega * sin(theta)
        let center = CGPoint(x: x0 + vx * fall, y: y0 + vy * fall + 0.5 * gravity * fall * fall)
        let opacity = 1 - min(max((center.y - cardBottom) / fadeDistance, 0), 1)
        return (center, theta + omega * fall - theta0, opacity)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let state = Self.state(at: max(context.date.timeIntervalSince(start), 0))
            Path { path in
                let a = Self.inset, w = Self.size.width, h = Self.size.height
                path.move(to: CGPoint(x: a.width * z, y: a.height * z))
                path.addLine(to: CGPoint(x: (w - a.width) * z, y: (h - a.height) * z))
                path.move(to: CGPoint(x: a.width * z, y: (h - a.height) * z))
                path.addLine(to: CGPoint(x: (w - a.width) * z, y: a.height * z))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.6 * z, lineCap: .round))
            .frame(width: cell.width, height: cell.height)
            // θ grows counterclockwise on screen (y runs down), the opposite of SwiftUI's rotation.
            .rotationEffect(.radians(-state.turn))
            .offset(x: (state.center.x - Self.center.x) * z, y: (state.center.y - Self.center.y) * z)
            .opacity(state.opacity)
        }
        .allowsHitTesting(false)
    }
}

/// A ball's path from its check box into the jar: an arc up and over to just above the jar's open neck, then down
/// through the neck to its resting place, so it never crosses the glass.
private struct BallFlight: ViewModifier, Animatable {
    var progress: CGFloat
    let start: CGPoint
    let mouth: CGPoint
    let slot: CGPoint
    /// How far the arc rises above the higher of its ends.
    var lift: CGFloat = 80

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.position(point)
    }

    private var point: CGPoint {
        let arcShare: CGFloat = 0.8
        if progress <= arcShare {
            let t = progress / arcShare, u = 1 - t
            let apex = CGPoint(x: (start.x + mouth.x) / 2, y: min(start.y, mouth.y) - lift)
            return CGPoint(x: u * u * start.x + 2 * u * t * apex.x + t * t * mouth.x,
                           y: u * u * start.y + 2 * u * t * apex.y + t * t * mouth.y)
        }
        let t = (progress - arcShare) / (1 - arcShare)
        return CGPoint(x: mouth.x + (slot.x - mouth.x) * t, y: mouth.y + (slot.y - mouth.y) * t)
    }
}

/// An apothecary jar's glass: open at the neck for the outline, closed for filling.
private struct JarOutline: Shape {
    var closed = false

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, x = rect.minX, y = rect.minY
        var path = Path()
        path.move(to: CGPoint(x: x + w * 0.34, y: y + h * 0.13))
        path.addLine(to: CGPoint(x: x + w * 0.34, y: y + h * 0.22))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.06, y: y + h * 0.38), control: CGPoint(x: x + w * 0.06, y: y + h * 0.24))
        path.addLine(to: CGPoint(x: x + w * 0.06, y: y + h * 0.88))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.2, y: y + h), control: CGPoint(x: x + w * 0.06, y: y + h))
        path.addLine(to: CGPoint(x: x + w * 0.8, y: y + h))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.94, y: y + h * 0.88), control: CGPoint(x: x + w * 0.94, y: y + h))
        path.addLine(to: CGPoint(x: x + w * 0.94, y: y + h * 0.38))
        path.addQuadCurve(to: CGPoint(x: x + w * 0.66, y: y + h * 0.22), control: CGPoint(x: x + w * 0.94, y: y + h * 0.24))
        path.addLine(to: CGPoint(x: x + w * 0.66, y: y + h * 0.13))
        if closed { path.closeSubpath() }
        return path
    }
}

// MARK: Slide 3: four concrete pillars

/// The Harada Method idea (its Mandala chart) in beats: one ambition, then four pillars around it, then a small real goal in each,
/// then a few extra habits in the corners. Continue zooms into the Fitness pillar, which opens into the picker.
private struct InspirationSlide: View {
    let zoomingIn: Bool
    /// The reveal is starting (the progress bar times itself to it).
    var onPlay: () -> Void = {}
    @State private var beat = 0

    /// The reveal, one box at a time but briskly: each pause before a beat, in order. About 5 s in all.
    private static let steps: [(beat: Int, delay: Double)] = {
        var steps: [(Int, Double)] = [(1, 0.15)]
        for k in 0..<4 { steps += [(2 + 2 * k, k == 0 ? 0.55 : 0.35), (3 + 2 * k, 0.3)] }
        for c in 0..<4 { steps.append((PillarGrid.cornersBeat + c, c == 0 ? 0.4 : 0.22)) }
        steps.append((PillarGrid.footnoteBeat, 0.4))
        return steps
    }()
    /// From the first pause to the last beat's fade finishing.
    static let duration = steps.reduce(0) { $0 + $1.delay } + 0.6

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            PillarGrid(beat: beat, zoomingIn: zoomingIn)
            // The gap and the copy give a little in the smallest window, so the copy never wraps onto stray words.
            Spacer(minLength: PillarGrid.minTextSpacing)
                .frame(maxWidth: PillarGrid.textSpacing)
            VStack(alignment: .leading, spacing: 14) {
                Text("One ambition,\nfour pillars")
                    .font(.system(size: 32, weight: .regular, design: .serif))
                    .foregroundStyle(GrainUI.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(beat >= 1 ? 1 : 0)
                    .offset(y: beat >= 1 ? 0 : 6)
                Text("Inspired by the Harada Method, created by Japanese educator Takashi Harada. It breaks one big ambition into small daily habits. Shohei Ohtani used it to reach the majors.")
                    .font(.system(size: 14))
                    .foregroundStyle(GrainUI.ink.opacity(0.68))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(beat >= 2 ? 1 : 0)
                Text("Grain starts you with four,\neach with one small goal.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GrainUI.forest)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(beat >= PillarGrid.footnoteBeat ? 1 : 0)
            }
            .frame(minWidth: PillarGrid.minTextWidth, maxWidth: PillarGrid.textWidth, alignment: .leading)
            .opacity(zoomingIn ? 0 : 1)
            .animation(.easeOut(duration: 0.35), value: zoomingIn)
        }
        .task {
            // The first beat follows straight on from slide 2 fading out: "One ambition" scales up where it stands.
            // Then one box at a time: a pillar, the weekly goal growing out of it, the next pillar, and so on
            // around; then the four corner habits; then the footnote.
            onPlay()
            for (value, delay) in Self.steps {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                withAnimation(.easeOut(duration: 0.6)) { beat = value }
            }
        }
    }
}

private struct PillarGrid: View {
    let beat: Int
    let zoomingIn: Bool

    /// The reveal, one box at a time: "One ambition" at beat 1; pillar k (top, right, bottom, left) at 2 + 2k and
    /// its weekly goal at 3 + 2k; the corner habits from `cornersBeat`, one each beat; the footnote last.
    static let cornersBeat = 10
    static let footnoteBeat = 14
    private func tileBeat(_ index: Int) -> Int { 2 + 2 * order(index) }
    private func cornerBeat(_ index: Int) -> Int { Self.cornersBeat + ([0: 0, 2: 1, 8: 2, 6: 3][index] ?? 0) }

    static let textSpacing: CGFloat = 52
    static let minTextSpacing: CGFloat = 36
    /// Widths at which the copy breaks cleanly (the paragraph ends on a whole sentence): 320 where there's room,
    /// 264 in the smallest window.
    static let textWidth: CGFloat = 320
    static let minTextWidth: CGFloat = 264

    private let cell: CGFloat = 72
    private let gap: CGFloat = 9
    /// The concrete-habit boxes reaching out from each pillar: how far they stand off, and their size.
    private let reach: CGFloat = 7
    private let sideBox = CGSize(width: 66, height: 50)
    private let endBox = CGSize(width: 72, height: 36)
    /// Orthogonal neighbours of the center: the four pillars.
    private let pillars: [Int: Pillar] = [1: .fitness, 3: .academic, 5: .projects, 7: .creative]
    /// The corners: more small habits that could grow under the pillars beside them.
    private let habits: [Int: String] = [0: "Lights out 10:45", 2: "Stretch 5 min", 6: "10 flashcards", 8: "Sketch 10 min"]

    private var side: CGFloat { cell * 3 + gap * 2 }
    /// The grid plus the habit boxes around it.
    private var size: CGSize {
        CGSize(width: side + 2 * (sideBox.width + reach), height: side + 2 * (endBox.height + reach))
    }
    private var origin: CGPoint { CGPoint(x: sideBox.width + reach, y: endBox.height + reach) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                ConnectorTicks(cell: cell, gap: gap, orthogonal: true, diagonal: false)
                    .stroke(GrainUI.honey, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .opacity(beat >= tileBeat(3) && !zoomingIn ? 0.9 : 0)  // once all four pillars stand
                ConnectorTicks(cell: cell, gap: gap, orthogonal: false, diagonal: true)
                    .stroke(GrainUI.honey.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [2, 3]))
                    .opacity(beat >= Self.cornersBeat && !zoomingIn ? 0.9 : 0)
            }
            .frame(width: side, height: side)
            .offset(x: origin.x, y: origin.y)
            .animation(.easeOut(duration: 0.25), value: zoomingIn)
            ForEach(0..<9, id: \.self) { index in
                tile(index)
                    .frame(width: cell, height: cell)
                    .offset(x: origin.x + CGFloat(index % 3) * (cell + gap), y: origin.y + CGFloat(index / 3) * (cell + gap))
                    // Zooming in: everything but "One ambition" steps back first.
                    .opacity(zoomingIn && index != 4 ? 0 : 1)
                    .animation(.easeOut(duration: 0.3), value: zoomingIn)
            }
            ForEach([1, 5, 7, 3], id: \.self) { index in
                habitBox(index)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // Grows straight out of the "One ambition" tile's own center (the grid's center), where it stands.
        .scaleEffect(zoomingIn ? 3.2 : 1, anchor: .center)
        .opacity(zoomingIn ? 0 : 1)
        .animation(.easeIn(duration: 0.85), value: zoomingIn)
        .accessibilityElement()
        .accessibilityLabel("A Mandala Chart: one ambition in the center; Fitness, Academic, Projects and Creative around it, each with one concrete weekly goal.")
    }

    @ViewBuilder
    private func tile(_ index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        if index == 4 {
            ZStack {
                shape.fill(GrainUI.forest)
                    .shadow(color: GrainUI.forest.opacity(0.25), radius: 8, y: 3)
                Text("One\nambition")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(GrainUI.parchment)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(GrainUI.honey, lineWidth: 1.5)
                    .padding(-5)
            }
            .opacity(beat >= 1 ? 1 : 0)
            .scaleEffect(beat >= 1 ? 1 : 0.86)
            .animation(.spring(duration: 0.75, bounce: 0.18), value: beat >= 1)
        } else if let pillar = pillars[index] {
            // Tinted from the outer edge (sand) toward the center (honey).
            let dx = CGFloat(1 - index % 3), dy = CGFloat(1 - index / 3)
            let gradient = LinearGradient(colors: [GrainUI.sand.opacity(0.45), GrainUI.honey.opacity(0.22)],
                                          startPoint: UnitPoint(x: 0.5 - dx * 0.5, y: 0.5 - dy * 0.5),
                                          endPoint: UnitPoint(x: 0.5 + dx * 0.5, y: 0.5 + dy * 0.5))
            HStack(spacing: 5) {
                Circle().fill(pillar.color).frame(width: 7, height: 7)
                Text(pillar.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(GrainUI.ink.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { shape.fill(Color.white.opacity(0.5)) }
            .background { shape.fill(gradient) }
            .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
            .opacity(beat >= tileBeat(index) ? 1 : 0)
            .scaleEffect(beat >= tileBeat(index) ? 1 : 0.9)
            .animation(.spring(duration: 0.5, bounce: 0.15), value: beat >= tileBeat(index))
        } else {
            Text(habits[index] ?? "")
                .font(.system(size: 11))
                .foregroundStyle(GrainUI.ink.opacity(0.5))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { shape.fill(GrainUI.ink.opacity(0.03)) }
                .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.14), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])) }
                .opacity(beat >= cornerBeat(index) ? 1 : 0)
                .scaleEffect(beat >= cornerBeat(index) ? 1 : 0.94)
                .animation(.easeOut(duration: 0.4), value: beat >= cornerBeat(index))
        }
    }

    private func order(_ index: Int) -> Int { [1: 0, 5: 1, 7: 2, 3: 3][index] ?? 0 }

    /// A pillar's concrete weekly goal, in a muted box reaching outward from its tile.
    private func habitBox(_ index: Int) -> some View {
        let pillar = pillars[index] ?? .fitness
        let goal = GoalStore.starterTemplates.first { $0.pillar == pillar }?.title ?? ""
        let column = CGFloat(index % 3), row = CGFloat(index / 3)
        let tileX = origin.x + column * (cell + gap), tileY = origin.y + row * (cell + gap)
        // Which way is outward from the center, and where the box sits on that side.
        let out = CGVector(dx: column - 1, dy: row - 1)
        let box = out.dx == 0 ? endBox : sideBox
        let x = out.dx < 0 ? tileX - reach - box.width : out.dx > 0 ? tileX + cell + reach : tileX + (cell - box.width) / 2
        let y = out.dy < 0 ? tileY - reach - box.height : out.dy > 0 ? tileY + cell + reach : tileY + (cell - box.height) / 2
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let shown = beat >= tileBeat(index) + 1 && !zoomingIn
        return ZStack {
            // A short stem across the gap back to the pillar.
            Path { path in
                let mid = CGPoint(x: box.width / 2, y: box.height / 2)
                let start = CGPoint(x: mid.x - out.dx * (box.width / 2), y: mid.y - out.dy * (box.height / 2))
                path.move(to: start)
                path.addLine(to: CGPoint(x: start.x - out.dx * reach, y: start.y - out.dy * reach))
            }
            .stroke(GrainUI.ink.opacity(0.18), lineWidth: 1)
            Text(goal)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(GrainUI.ink.opacity(0.62))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.9)
                .padding(.horizontal, 5)
                .frame(width: box.width, height: box.height)
                .background { shape.fill(GrainUI.ink.opacity(0.055)) }
                .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
        }
        .frame(width: box.width, height: box.height)
        // Grows out from its pillar.
        .offset(x: shown ? 0 : -out.dx * 6, y: shown ? 0 : -out.dy * 6)
        .opacity(shown ? 1 : 0)
        .animation(zoomingIn ? .easeOut(duration: 0.25)
                             : .easeOut(duration: 0.4), value: shown)
        .offset(x: x, y: y)
    }
}

/// Short ticks across the gaps from the outer tiles to the center tile.
private struct ConnectorTicks: Shape {
    let cell: CGFloat
    let gap: CGFloat
    var orthogonal = true
    var diagonal = true

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let near = cell + 3, d = gap - 6                     // inside one gap, just clear of both tiles
        let mid = cell * 1.5 + gap                           // the center of the grid
        let far = cell * 2 + gap * 2 - 3
        if orthogonal {
            path.move(to: CGPoint(x: mid, y: near)); path.addLine(to: CGPoint(x: mid, y: near + d))
            path.move(to: CGPoint(x: mid, y: far)); path.addLine(to: CGPoint(x: mid, y: far - d))
            path.move(to: CGPoint(x: near, y: mid)); path.addLine(to: CGPoint(x: near + d, y: mid))
            path.move(to: CGPoint(x: far, y: mid)); path.addLine(to: CGPoint(x: far - d, y: mid))
        }
        if diagonal {
            path.move(to: CGPoint(x: near, y: near)); path.addLine(to: CGPoint(x: near + d, y: near + d))
            path.move(to: CGPoint(x: far, y: near)); path.addLine(to: CGPoint(x: far - d, y: near + d))
            path.move(to: CGPoint(x: near, y: far)); path.addLine(to: CGPoint(x: near + d, y: far - d))
            path.move(to: CGPoint(x: far, y: far)); path.addLine(to: CGPoint(x: far - d, y: far - d))
        }
        return path
    }
}

// MARK: Slide 4: one goal per pillar

private struct GoalsSlide: View {
    @Binding var goals: [GoalStore.StarterGoal]
    @FocusState private var focusedGoal: UUID?
    /// The row whose pillar picker is open, if any.
    @State private var openPicker: UUID?
    /// The entrance, one thing at a time: 1 the title, 2 the goal row(s), 3 adding another.
    @State private var stage = 0
    /// Something broad to break down, and the mold it opens.
    @State private var vagueText = ""
    @State private var breakdown: GoalMoldView.Request?
    /// The row being broken down, which the shaped goal replaces; nil adds it.
    @State private var reshaping: UUID?
    static let entranceDuration = 0.3 + 0.75 + 0.6 + 0.5

    static let maxGoals = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SlideTitle("Pick a weekly goal for a pillar")
                Text("Repeats weekly in Today until done. You can adjust it every month.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrainUI.ink.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            .opacity(stage >= 1 ? 1 : 0)
            .offset(y: stage >= 1 ? 0 : 6)
            .padding(.bottom, 24)

            // The same mold as the sidebar's "Break down a goal": a first go at making something vague concrete.
            HStack(spacing: 12) {
                TextField("", text: $vagueText)
                    .textFieldStyle(.plain)
                    .paperPlaceholder("Something vague, like “read more”", isShown: vagueText.isEmpty)
                    .font(.system(size: 13.5))
                    .foregroundStyle(GrainUI.ink)
                    .onSubmit(breakDown)
                    .accessibilityLabel("A vague goal to break down")
                TextLink(title: "Break it down →", size: 13, action: breakDown)
                    .disabled(goals.count >= Self.maxGoals)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(GrainUI.ink.opacity(0.04))
            }
            .opacity(stage >= 2 ? (goals.count >= Self.maxGoals ? 0.4 : 1) : 0)
            .offset(y: stage >= 2 ? 0 : 6)
            .padding(.bottom, 20)
            .sheet(item: $breakdown) { request in
                GoalMoldView(request: request, returnContinues: false, onSave: take)
            }

            VStack(spacing: 0) {
                OnboardingHairline()
                ForEach($goals) { $goal in
                    let id = goal.id
                    StarterRow(goal: $goal, focus: $focusedGoal,
                               pickerOpen: Binding(get: { openPicker == id }, set: { openPicker = $0 ? id : nil }),
                               onRemove: goals.count > 1 ? { remove(id) } : nil,
                               onBreakDown: { key in
                                   reshaping = id
                                   breakdown = .init(text: goal.title, moldKey: key, pillar: goal.pillar)
                               })
                        .zIndex(openPicker == id ? 1 : 0)  // its picker floats over the rows below
                        .transition(.opacity.combined(with: .offset(y: -4)))
                    OnboardingHairline()
                }
            }
            .opacity(stage >= 2 ? 1 : 0)
            .offset(y: stage >= 2 ? 0 : 6)
            .zIndex(1)

            Button(action: addAnother) {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Add another pillar")
                        .font(.system(size: 13))
                    Text("Optional")
                        .font(.system(size: 11))
                        .foregroundStyle(GrainUI.ink.opacity(0.4))
                }
                .foregroundStyle(GrainUI.forest)
                .padding(.vertical, 10)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 16)
            .disabled(goals.count >= Self.maxGoals)
            .opacity(stage >= 3 ? (goals.count >= Self.maxGoals ? 0.4 : 1) : 0)
        }
        // A click elsewhere on the slide closes an open picker.
        .background { Color.clear.contentShape(Rectangle()).onTapGesture { openPicker = nil } }
        .task {
            // (The progress bar fills over `entranceDuration`: these delays plus the last fade.)
            let steps: [(Int, Double)] = [(1, 0.3), (2, 0.75), (3, 0.6)]
            for (value, delay) in steps {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                withAnimation(.easeOut(duration: 0.5)) { stage = value }
            }
        }
    }

    /// Another row, filled in with the next pillar not yet used (its suggested goal); every part stays editable.
    private func addAnother() {
        let used = Set(goals.map(\.pillar))
        var goal = GoalStore.starterTemplates.first { !used.contains($0.pillar) }
            ?? GoalStore.StarterGoal(title: "", pillar: .projects, target: 2)
        goal.id = UUID()
        goal.isSelected = true
        withAnimation(.easeOut(duration: 0.25)) { goals.append(goal) }
        if goal.title.isEmpty { focusedGoal = goal.id }
    }

    private func breakDown() {
        guard goals.count < Self.maxGoals else { return }
        reshaping = nil
        breakdown = .init(text: vagueText, moldKey: GoalMold.matching(vagueText)?.id)
    }

    /// The shaped goal joins the list, or takes the place of the suggested starter if nobody has touched it.
    private func take(_ shaped: ShapedGoal) {
        var goal = GoalStore.StarterGoal(title: shaped.title, pillar: shaped.pillar, target: shaped.target,
                                         days: shaped.days,
                                         firstStep: shaped.firstStep)
        if let index = goals.firstIndex(where: { $0.id == reshaping }) {
            goal.id = goals[index].id
            withAnimation(.easeOut(duration: 0.25)) { goals[index] = goal }
            return
        }
        vagueText = ""
        withAnimation(.easeOut(duration: 0.25)) {
            if goals == Array(GoalStore.starterTemplates.prefix(1)) { goals = [goal] } else { goals.append(goal) }
        }
    }

    private func remove(_ id: UUID) {
        if openPicker == id { openPicker = nil }
        withAnimation(.easeOut(duration: 0.2)) { goals.removeAll { $0.id == id } }
    }
}

private struct SlideTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 30, weight: .regular, design: .serif))
            .foregroundStyle(GrainUI.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One starter: a check box, its pillar, an editable title and how many times a week. The four suggested rows keep
/// their pillar; rows you add choose one.
private struct StarterRow: View {
    @Binding var goal: GoalStore.StarterGoal
    var focus: FocusState<UUID?>.Binding
    @Binding var pickerOpen: Bool
    /// Removes the row; nil when it's the only one.
    let onRemove: (() -> Void)?
    /// Opens the mold for a vague title; what it makes takes this row's place.
    let onBreakDown: (GoalMold.Key) -> Void

    var body: some View {
        VStack(spacing: 0) {
            row
            // The same quiet hint as under the sidebar's goal fields.
            VagueGoalNudge(text: goal.title, onReword: { title, pillar in
                goal.title = title
                if let pillar { goal.pillar = pillar }
            }, onBreakDown: onBreakDown)
            .padding(.leading, 120)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 6)
    }

    private var row: some View {
        HStack(spacing: 12) {
            OnboardingPillarPicker(pillar: $goal.pillar, isOpen: $pickerOpen)
                .frame(width: 108, alignment: .leading)
            TextField("Your weekly goal", text: $goal.title)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(GrainUI.ink)
                .focused(focus, equals: goal.id)
                .onSubmit { focus.wrappedValue = nil }  // Return finishes the title; it never skips ahead
            if let schedule = Weekdays.caption(for: goal.days) {
                Text(schedule)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GrainUI.ink.opacity(0.5))
                    .fixedSize()
            }
            TargetStepper(target: $goal.target)
            Button { onRemove?() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(GrainUI.ink.opacity(0.4))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Remove this goal")
            .opacity(onRemove == nil ? 0 : 1)
            .disabled(onRemove == nil)
        }
        // A count that no longer fits the chosen days goes back to any day.
        .onChange(of: goal.target) { _, target in
            if !goal.days.isEmpty, goal.days.count != target { goal.days = [] }
        }
        // A new pillar brings its own suggested goal, unless you've already written your own.
        .onChange(of: goal.pillar) { old, new in
            let templates = GoalStore.starterTemplates
            guard goal.title.isEmpty || goal.title == templates.first(where: { $0.pillar == old })?.title,
                  let suggestion = templates.first(where: { $0.pillar == new }) else { return }
            goal.title = suggestion.title
            goal.target = suggestion.target
        }
    }
}


/// A pillar chooser in Grain's own style: the current pillar with a chevron, opening a small parchment panel of
/// all four (no system menu).
struct OnboardingPillarPicker: View {
    @Binding var pillar: Pillar
    @Binding var isOpen: Bool

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { isOpen.toggle() } } label: {
            HStack(spacing: 5) {
                Circle().fill(pillar.color).frame(width: 7, height: 7)
                Text(pillar.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(GrainUI.ink.opacity(0.75))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(GrainUI.ink.opacity(0.4))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(GrainUI.ink.opacity(isOpen ? 0.08 : 0.04))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Category: decides which keepsake it drops")
        .overlay(alignment: .topLeading) {
            if isOpen {
                panel
                    .offset(y: 28)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
    }

    private var panel: some View {
        VStack(spacing: 2) {
            ForEach(Pillar.allCases) { option in
                PillarOption(pillar: option, isSelected: option == pillar) {
                    pillar = option
                    withAnimation(.easeOut(duration: 0.12)) { isOpen = false }
                }
            }
        }
        .padding(5)
        .background {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            shape.fill(GrainUI.parchment)
                .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.12), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        }
        .fixedSize()
    }
}

private struct PillarOption: View {
    let pillar: Pillar
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(pillar.color).frame(width: 7, height: 7)
                Text(pillar.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(GrainUI.ink.opacity(0.85))
                Spacer(minLength: 12)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GrainUI.forest)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(width: 148)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? GrainUI.honey.opacity(0.18) : GrainUI.ink.opacity(isHovering ? 0.05 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct TargetStepper: View {
    @Binding var target: Int

    var body: some View {
        HStack(spacing: 4) {
            stepButton("minus", enabled: target > 1) { target -= 1 }
            Text("\(target)× a week")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(GrainUI.ink.opacity(0.7))
                .frame(minWidth: 62)
            stepButton("plus", enabled: target < 7) { target += 1 }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(GrainUI.ink.opacity(enabled ? 0.6 : 0.2))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Spotlight tour

private struct SpotlightTour: View {
    let stop: Int
    let targets: [SpotlightTarget: CGRect]
    let checkedOff: Bool
    let hasGoals: Bool
    let isOnShelf: Bool
    /// Only until the first Next: after that, the tour is finished, not skipped.
    let canSkip: Bool
    let onBack: () -> Void
    let onNext: () -> Void
    let onSkip: () -> Void

    private var target: SpotlightTarget { [.sidebar, .sidebar, .viewToggle, .coins, .jarCounter][stop - 1] }
    /// What this stop frames. The daily-tasks stop frames just "+ Add goal": the last row of the goals card.
    private var targetRect: CGRect? {
        guard let rect = targets[target] else { return nil }
        guard stop == 2 else { return rect }
        return CGRect(x: rect.minX + 8, y: rect.maxY - 40, width: rect.width - 16, height: 34)
    }

    var body: some View {
        let copy = Self.copy(stop: stop, checkedOff: checkedOff, hasGoals: hasGoals, isOnShelf: isOnShelf)
        Spotlight(rect: targetRect,
                  side: target == .viewToggle ? .below : target == .jarCounter ? .above : .right,
                  // The coin counter lives inside the sidebar: the callout clears the whole panel, not just the counter.
                  clearing: target == .coins ? (targets[.sidebar]?.maxX ?? 0) + 6 : 0,
                  // The totals would open under the callout.
                  letsClicksThrough: target != .jarCounter,
                  stop: stop, count: OnboardingView.tourLength, title: copy.title, message: copy.message,
                  // Stops that ask you to try the highlighted control (until you have).
                  invitesTrying: (stop == 1 && !checkedOff) || stop == 3,
                  skipTitle: canSkip ? "Skip tour" : nil,
                  nextTitle: stop == OnboardingView.tourLength ? "Finish" : "Next",
                  onSkip: onSkip, onBack: stop > 1 ? onBack : nil, onNext: onNext)
    }

    private static func copy(stop: Int, checkedOff: Bool, hasGoals: Bool, isOnShelf: Bool) -> (title: String, message: String) {
        switch stop {
        case 1:
            if checkedOff { return ("There it is", "Every goal you finish leaves a keepsake in this month's jar.") }
            return ("Your goals", hasGoals
                    ? "Tick a goal in Today and watch it drop into the jar."
                    : "Add a goal here, then tick it. Watch it drop into the jar.")
        case 2:
            return ("Daily tasks", "Quick add takes a small task anytime. For something vague, Break down a goal is right beside it.")
        case 3:
            if isOnShelf { return ("Your shelf", "Every sealed month stands here. Press ⌘1 to head back to the desk.") }
            return ("Desk and Shelf", "Click Shelf, or press ⌘2, to see where sealed months go.")
        case 4:
            return ("Coins and the shop", "Finished goals earn coins. Spend them on desk upgrades to make this space feel like home.")
        default:
            return ("The monthly jar", "This counts the month's tasks. Click it for totals by pillar. When the month ends, cork the jar and it joins your shelf.")
        }
    }
}

/// Everything dims except one framed element, with a leader line to a short callout. The desk tour and the first
/// new month's guide are both made of these.
struct Spotlight: View {
    enum Side { case right, below, above }

    /// What to frame, in this view's coordinates.
    let rect: CGRect?
    /// Where the callout goes; nil picks the side with more room, above or below.
    var side: Side?
    /// The callout stays right of this, for an element inside a wider panel.
    var clearing: CGFloat = 0
    /// Whether the framed element can still be used.
    var letsClicksThrough = true
    let stop: Int
    let count: Int
    let title: String
    let message: String
    var invitesTrying = false
    /// Nil once it can't be skipped.
    let skipTitle: String?
    let nextTitle: String
    let onSkip: () -> Void
    var onBack: (() -> Void)?
    let onNext: () -> Void
    @State private var calloutHeight: CGFloat = 150
    @FocusState private var isFocused: Bool

    private static let calloutWidth: CGFloat = 300
    private static let gap: CGFloat = 46
    private static let margin: CGFloat = 14

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let hole = rect.map { $0.insetBy(dx: -6, dy: -6) }
            let layout = hole.map { calloutLayout(for: $0, in: size) }
            ZStack(alignment: .topLeading) {
                // The dimming reaches up behind the window buttons, past this view's own top edge.
                let top = proxy.safeAreaInsets.top
                let scrim = SpotlightScrim(hole: hole?.offsetBy(dx: 0, dy: top) ?? .zero)
                scrim
                    .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                    // Clicks inside the cutout reach the desk; everywhere else they stop here.
                    .contentShape(letsClicksThrough ? AnyShape(scrim) : AnyShape(Rectangle()), eoFill: true)
                    .onTapGesture {}
                    .frame(width: size.width, height: size.height + top)
                    .offset(y: -top)

                if let hole, let layout {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(GrainUI.honey, lineWidth: invitesTrying ? 2 : 1.5)
                        .frame(width: hole.width, height: hole.height)
                        .offset(x: hole.minX, y: hole.minY)
                        .allowsHitTesting(false)
                    LeaderLine(from: layout.lineStart, to: layout.lineEnd)
                        .allowsHitTesting(false)
                    callout
                        .offset(x: layout.origin.x, y: layout.origin.y)
                } else {
                    // Target not on screen (shouldn't happen): the callout alone, centered.
                    callout
                        .offset(x: (size.width - Self.calloutWidth) / 2, y: (size.height - calloutHeight) / 2)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .animation(.easeInOut(duration: 0.4), value: stop)
        .animation(.easeInOut(duration: 0.25), value: title)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(keys: [.return, .rightArrow, .leftArrow, .escape]) { press in
            switch press.key {
            case .leftArrow: onBack?()
            case .escape: if skipTitle != nil { onSkip() }
            default: onNext()
            }
            return .handled
        }
    }

    private var callout: some View {
        // Every card shares one structure: 16 padding all round; a 14pt eyebrow row (TRY IT, the counter); 8 to the
        // title; 6 to the message; 14 to a 28pt row of buttons.
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                if invitesTrying {
                    Text("TRY IT")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(GrainUI.honey)
                }
                Spacer()
                Text("\(stop) of \(count)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(GrainUI.ink.opacity(0.4))
            }
            .frame(height: 14)
            Text(title)
                .font(.system(size: 20, weight: .medium, design: .serif))
                .foregroundStyle(GrainUI.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(message)
                .font(.system(size: 13.5))
                .foregroundStyle(GrainUI.ink.opacity(0.75))
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            HStack(spacing: 14) {
                if let skipTitle {
                    Button(skipTitle, action: onSkip)
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(GrainUI.ink.opacity(0.5))
                }
                Spacer()
                if let onBack {
                    Button("Back", action: onBack)
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(GrainUI.ink.opacity(0.6))
                }
                PrimaryButton(title: nextTitle, compact: true, action: onNext)
            }
            .frame(height: 28)
            .padding(.top, 14)
        }
        .padding(16)
        .frame(width: Self.calloutWidth)
        .background { OnboardingSurface(cornerRadius: 14) }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { calloutHeight = $0 }
    }

    /// Where the callout goes and where the leader line runs, given the framed target.
    private func calloutLayout(for hole: CGRect, in size: CGSize) -> (origin: CGPoint, lineStart: CGPoint, lineEnd: CGPoint) {
        let width = Self.calloutWidth, gap = Self.gap, margin = Self.margin
        func clampX(_ x: CGFloat) -> CGFloat { min(max(x, margin), size.width - width - margin) }
        func clampY(_ y: CGFloat) -> CGFloat { min(max(y, margin), size.height - calloutHeight - margin) }
        switch side ?? (hole.midY < size.height / 2 ? .below : .above) {
        case .right:
            // The line leaves the frame's right edge (near the top of a tall frame) and meets the callout's title.
            let lineY = hole.height > 160 ? hole.minY + 64 : hole.midY
            let origin = CGPoint(x: clampX(max(hole.maxX, clearing) + gap), y: clampY(lineY - 30))
            let endY = min(max(lineY, origin.y + 12), origin.y + calloutHeight - 12)
            return (origin, CGPoint(x: hole.maxX, y: lineY), CGPoint(x: origin.x, y: endY))
        case .below:
            let origin = CGPoint(x: clampX(hole.maxX - width), y: clampY(hole.maxY + gap))
            let x = min(max(hole.midX, origin.x + 16), origin.x + width - 16)
            return (origin, CGPoint(x: x, y: hole.maxY), CGPoint(x: x, y: origin.y))
        case .above:
            let origin = CGPoint(x: clampX(hole.midX - width / 2), y: clampY(hole.minY - gap - calloutHeight))
            let x = min(max(hole.midX, origin.x + 16), origin.x + width - 16)
            return (origin, CGPoint(x: x, y: hole.minY), CGPoint(x: x, y: origin.y + calloutHeight))
        }
    }
}

/// The dimmed screen with one rounded cutout; the cutout glides from stop to stop.
private struct SpotlightScrim: Shape {
    var hole: CGRect

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(hole.minX, hole.minY), AnimatablePair(hole.width, hole.height)) }
        set { hole = CGRect(x: newValue.first.first, y: newValue.first.second, width: newValue.second.first, height: newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if hole.width > 0, hole.height > 0 {
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: 12, height: 12), style: .continuous)
        }
        return path
    }
}

/// A thin parchment line with a small dot where it touches the framed element.
private struct LeaderLine: View {
    let from: CGPoint
    let to: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: from)
                path.addLine(to: to)
            }
            .stroke(GrainUI.parchment.opacity(0.9), lineWidth: 1)
            Circle()
                .fill(GrainUI.parchment)
                .frame(width: 5, height: 5)
                .offset(x: from.x - 2.5, y: from.y - 2.5)
        }
    }
}

// MARK: - Closing card

/// The first moment on the desk after choosing goals: a short, warm hello before the tour.
private struct DeskWelcomeCard: View {
    let onContinue: () -> Void
    @State private var shown = false
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
            VStack(spacing: 0) {
                Text("Welcome to your desk.")
                    .font(.system(size: 20, weight: .regular, design: .serif))
                    .foregroundStyle(GrainUI.ink)
                PrimaryButton(title: "Show me around", compact: true, action: onContinue)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 30)
            .padding(.top, 26)
            .padding(.bottom, 22)
            .frame(width: 300)
            .background { OnboardingSurface(cornerRadius: 16) }
            .scaleEffect(shown ? 1 : 0.97)
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.45), value: shown)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
            shown = true
        }
        .onKeyPress(keys: [.return, .space]) { _ in
            onContinue()
            return .handled
        }
    }
}

private struct FinaleCard: View {
    /// The starter coins this run gave (0 if they were claimed before).
    let coins: Int
    let onOpenDesk: () -> Void
    let onVisitShop: () -> Void
    @State private var shown = false
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
            VStack(spacing: 0) {
                Text("You're all set.")
                    .font(.system(size: 30, weight: .regular, design: .serif))
                    .foregroundStyle(GrainUI.ink)
                Text("When the month ends, Grain shows how your goals went and helps you adjust them.")
                    .font(.system(size: 14))
                    .foregroundStyle(GrainUI.ink.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                if coins > 0 {
                    HStack(spacing: 10) {
                        CoinGlyph(size: 18)  // the same coin as the sidebar's counter
                        Text("+\(coins) coins to start: enough for one shop item.")
                            .font(.system(size: 13))
                            .foregroundStyle(GrainUI.ink.opacity(0.75))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(GrainUI.honey.opacity(0.12))
                    }
                    .padding(.top, 20)
                    .scaleEffect(shown ? 1 : 0.96)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(duration: 0.5, bounce: 0.3).delay(0.25), value: shown)
                }
                PrimaryButton(title: "Open my desk", action: onOpenDesk)
                    .padding(.top, 24)
                Button("Visit the shop", action: onVisitShop)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(GrainUI.forest.opacity(0.85))
                    .padding(.top, 12)
            }
            .padding(.horizontal, 32)
            .padding(.top, 32)
            .padding(.bottom, 22)
            .frame(width: 400)
            .background { OnboardingSurface(cornerRadius: 18) }
            .scaleEffect(shown ? 1 : 0.97)
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.35), value: shown)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
            shown = true
        }
        .onKeyPress(keys: [.return, .space, .escape]) { _ in
            onOpenDesk()
            return .handled
        }
    }
}

// MARK: - Shared pieces

struct PrimaryButton: View {
    let title: String
    var compact = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 12 : 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(GrainUI.parchment)
                .padding(.horizontal, compact ? 12 : 18)
                .padding(.vertical, compact ? 6 : 9)
                .background {
                    RoundedRectangle(cornerRadius: compact ? 8 : 10, style: .continuous)
                        .fill(GrainUI.forest.opacity(isHovering ? 1 : 0.92))
                }
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

/// Solid warm parchment with a thin honey rule on top, a hairline edge and a soft shadow.
private struct OnboardingSurface: View {
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape.fill(GrainUI.parchment)
            .overlay {
                VStack(spacing: 0) {
                    Rectangle().fill(GrainUI.honey).frame(height: 3)
                    Spacer(minLength: 0)
                }
                .clipShape(shape)
            }
            .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.10), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.18), radius: 16, y: 7)
    }
}

private struct OnboardingHairline: View {
    var body: some View {
        Rectangle().fill(GrainUI.ink.opacity(0.08)).frame(height: 0.5)
    }
}

extension GrainUI {
    static let parchment = Color(nsColor: GrainPalette.warmWhite)
    static let forest = Color(nsColor: GrainPalette.forestGreen)
    static let honey = Color(nsColor: GrainPalette.honeyYellow)
}
