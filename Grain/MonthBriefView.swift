//
//  MonthBriefView.swift
//  Grain
//

import SwiftUI

/// The month's brief, once its jar is sealed: how each weekly goal went, a smaller target for one that kept slipping,
/// and a stepper to adjust any of them. Targets are a draft until "Start <month>"; closing it changes nothing.
struct MonthBriefView: View {
    let store: GoalStore
    /// Opens the Week tab, to add or remove goals.
    let onOpenWeek: () -> Void
    /// The first review's guide, on its stop here (2 to `guideLength`; the first is on the desk's card). Nil without one.
    @State private var guideStop: Int?
    static let guideLength = 4
    @Environment(\.dismiss) private var dismiss
    /// Targets changed here, by goal.
    @State private var targets: [WeeklyGoal.ID: Int] = [:]
    @State private var replacing: Replacement?
    @State private var listHeight: CGFloat = 0

    init(store: GoalStore, showsGuide: Bool = false, onOpenWeek: @escaping () -> Void) {
        self.store = store
        self.onOpenWeek = onOpenWeek
        _guideStop = State(initialValue: showsGuide ? 2 : nil)
    }

    private struct Replacement: Identifiable {
        let id: WeeklyGoal.ID
        let request: GoalMoldView.Request
    }

    var body: some View {
        let reviews = store.goalReviews
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.reviewTitle)
                    .font(.system(size: 22, weight: .regular, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                DismissButton { dismiss() }
                    .keyboardShortcut(guideStop == nil ? .cancelAction : nil)  // the guide uses Esc and Return
                    .padding(.trailing, -6)
            }
            Text(summary(reviews))
                .font(.system(size: 13))
                .foregroundStyle(GrainUI.ink.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(reviews) { review in
                        InspectorHairline()
                        BriefRow(review: review, target: target(for: review.goal), isGuided: guideStop != nil && review.id == reviews.first?.id) {
                            replacing = Replacement(id: review.id, request: .init(text: review.goal.title, pillar: review.goal.pillar))
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { listHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(listHeight, 330))
            .padding(.top, 16)
            InspectorHairline()

            HStack {
                TextLink(title: "Add or remove goals", size: 12) {
                    store.applyReview(targets: targets)
                    onOpenWeek()
                    dismiss()
                }
                Spacer()
                PrimaryButton(title: "Start \(store.activeMonthName)", compact: true) {
                    store.applyReview(targets: targets)
                    dismiss()
                }
                .keyboardShortcut(guideStop == nil ? .defaultAction : nil)
                .spotlightAnchor(.briefStart)
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 22)
        .frame(width: 480)
        .frame(minHeight: guideStop == nil ? nil : 460, alignment: .top)  // room for the callouts
        .foregroundStyle(GrainUI.ink)
        .background(GrainUI.parchment)
        .overlayPreferenceValue(SpotlightAnchorKey.self) { anchors in
            if let stop = guideStop {
                GeometryReader { proxy in
                    guide(stop, reviews: reviews, targets: anchors.mapValues { proxy[$0] })
                }
                .transition(.opacity)
            }
        }
        .environment(\.colorScheme, .light)
        .sheet(item: $replacing) { replacement in
            GoalMoldView(request: replacement.request, saveTitle: "Replace goal") { goal in
                targets[replacement.id] = nil  // the new goal brings its own
                store.replaceWeekly(replacement.id, with: goal)
            }
        }
    }

    private func guide(_ stop: Int, reviews: [GoalReview], targets: [SpotlightTarget: CGRect]) -> some View {
        let end = { withAnimation(.easeInOut(duration: 0.3)) { guideStop = nil } }
        let hasWeeks = reviews.first?.records.isEmpty == false
        let (target, title, message): (SpotlightTarget, String, String) = switch stop {
        case 2: (.briefGoal, "How each goal went", hasWeeks
                 ? "What you did out of what you planned. A missed day here and there is fine."
                 : "Full weeks show up here: what you did out of what you planned. Yours will be here next month.")
        case 3: (.briefAdvice, "Make it easier to keep",
                 "If a goal keeps slipping, try it fewer times a week or make it smaller. Slow progress is better than none.")
        default: (.briefStart, "Start the new month",
                  "This saves your changes. You'll get this look back every month.")
        }
        return Spotlight(rect: targets[target], letsClicksThrough: false, stop: stop, count: Self.guideLength,
                         title: title, message: message, skipTitle: stop == Self.guideLength ? nil : "Skip",
                         nextTitle: stop == Self.guideLength ? "Got it" : "Next", onSkip: end,
                         onBack: stop > 2 ? { guideStop = stop - 1 } : nil,
                         onNext: { if stop == Self.guideLength { end() } else { guideStop = stop + 1 } })
    }

    private func target(for goal: WeeklyGoal) -> Binding<Int> {
        Binding(get: { targets[goal.id] ?? goal.targetCount }, set: { targets[goal.id] = $0 })
    }

    private func summary(_ reviews: [GoalReview]) -> String {
        let done = reviews.reduce(0) { $0 + $1.done }, planned = reviews.reduce(0) { $0 + $1.planned }
        if planned == 0 { return "No full weeks to look back on yet. You can still adjust your goals for the month." }
        if done == planned { return "You did every one of your \(planned) planned sessions." }
        return "You did \(done) of \(planned) planned sessions."
    }
}

private struct BriefRow: View {
    let review: GoalReview
    @Binding var target: Int
    /// The row the first review's guide points at.
    var isGuided = false
    let onMakeSmaller: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                PillarDot(pillar: review.goal.pillar)
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.goal.title)
                        .font(.system(size: 13))
                        .foregroundStyle(GrainUI.ink.opacity(0.88))
                        .lineLimit(2)
                    Text(result)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(GrainUI.ink.opacity(0.55))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                WeeklyTargetStepper(target: $target)
                    .guideAnchor(.briefAdvice, isGuided && review.advice == nil)
            }
            if let advice = review.advice {
                VStack(alignment: .leading, spacing: 5) {
                    Text(message(advice))
                        .font(.system(size: 11.5))
                        .foregroundStyle(GrainUI.ink.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) {
                        if let suggestion = review.suggestedTarget {
                            // Keeps its place once taken, so the row doesn't jump.
                            TextLink(title: target == suggestion ? "Now \(suggestion)× a week" : "Try \(suggestion)× a week", size: 12) {
                                target = suggestion
                            }
                            .disabled(target == suggestion)
                        }
                        TextLink(title: isVague ? "Make it specific →" : "Make it smaller →", size: 12, action: onMakeSmaller)
                            .help(isVague ? "Give it a size or a count" : "Turn it into a smaller goal")
                    }
                }
                .guideAnchor(.briefAdvice, isGuided)
                .padding(.leading, 17)
            }
        }
        .guideAnchor(.briefGoal, isGuided)
        .padding(.vertical, 11)
    }

    private var isVague: Bool {
        if case .vague = review.advice { true } else { false }
    }

    private func message(_ advice: GoalReview.Advice) -> String {
        switch advice {
        case .vague(let example):
            review.keepsSlipping
                ? "A little vague, which makes it easy to put off. Something small like “\(example)” still counts as progress."
                : "A little vague, so it’s hard to tell when it’s done. You could try “\(example)”."
        case .smaller(let example?): "Slow progress is better than none. You could try “\(example)”."
        case .unsized: "Slow progress is better than none. Fewer days, or just one small part of it, may be easier to keep."
        case .smaller(nil): "Slow progress is better than none. A smaller goal may be easier to keep."
        }
    }

    private var result: String {
        if review.isReplaced { return "Starting fresh" }
        if review.records.isEmpty { return "No full weeks yet" }
        let count = "\(review.done) of \(review.planned) done"
        return review.missed == 0 ? count : "\(count) · \(review.missed) missed"
    }
}

private extension View {
    @ViewBuilder
    func guideAnchor(_ target: SpotlightTarget, _ isOn: Bool) -> some View {
        if isOn { spotlightAnchor(target) } else { self }
    }
}
