//
//  GoalMoldView.swift
//  Grain
//

import SwiftUI

/// A goal shaped by the mold, ready to add.
struct ShapedGoal: Equatable {
    var title: String
    var pillar: Pillar
    var target: Int
    /// Days it appears in Today; empty means any day.
    var days: Set<Int> = []
    /// A one-off starter task to put in Today, if it was asked for.
    var firstStep: String?
}

/// "Break down a goal": a broad goal becomes one concrete weekly goal in three short steps (the goal and its
/// category, what and how much, how often). The same view serves the sidebar, the first launch and a new month;
/// whoever presents it decides what saving does.
struct GoalMoldView: View {
    /// What to open with. A mold key (from the vagueness hint) starts on its prompts; Back still leads to step 1.
    struct Request: Identifiable, Equatable {
        let id = UUID()
        var text = ""
        var moldKey: GoalMold.Key?
        /// Used until the goal's own words point somewhere.
        var pillar: Pillar = .fitness
    }

    /// The last step's button.
    let saveTitle: String
    /// Return presses the main button. Off in the tutorial, where moving on takes a click.
    let returnContinues: Bool
    let onSave: (ShapedGoal) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var step: Int
    @State private var text: String
    @State private var category: MoldCategory
    /// Set once a category is chosen by hand: typing no longer changes it.
    @State private var categoryChosen = false
    /// The keepsake a Custom goal drops (the other categories bring their own).
    @State private var keepsake: Pillar
    @State private var subject = ""
    @State private var pick: String?
    @State private var customUnit = ""
    @State private var times = 3
    /// Chosen days (empty: any day). They always match `times`: picking days sets it, and a different count clears them.
    @State private var days: Set<Int> = []
    @State private var addsFirstStep = false
    /// × (or Esc, or a click outside) asks before throwing the goal away.
    @State private var confirmsDiscard = false
    /// The text and mold the prompts were filled in for, so going back and forth keeps what was typed.
    @State private var prepared: Prepared?
    @FocusState private var focus: Field?

    private enum Field { case goal, subject, unit }
    private struct Prepared: Equatable { let text: String, mold: GoalMold.Key }

    static let stepCount = 3

    /// `initialStep` is for previews and tests.
    init(request: Request = Request(), initialStep: Int? = nil, saveTitle: String = "Add goal",
         returnContinues: Bool = true, onSave: @escaping (ShapedGoal) -> Void) {
        self.saveTitle = saveTitle
        self.returnContinues = returnContinues
        self.onSave = onSave
        let category = Self.category(for: request.text, fallback: request.pillar)
        // Custom has no prompts of its own to jump to: its category is still worth choosing first.
        let jumps = request.moldKey != nil && request.moldKey != .custom
        _step = State(initialValue: initialStep ?? (jumps ? 1 : 0))
        _text = State(initialValue: request.text)
        _category = State(initialValue: category)
        _keepsake = State(initialValue: category.pillar ?? request.pillar)
        if initialStep ?? (jumps ? 1 : 0) > 0 {
            let mold = GoalMold.mold(for: category, text: request.text)
            _subject = State(initialValue: Self.startingSubject(mold, text: request.text))
            _pick = State(initialValue: Self.startingPick(mold))
            _times = State(initialValue: mold.defaultTimesPerWeek)
            _prepared = State(initialValue: Prepared(text: request.text, mold: mold.id))
        }
    }

    private var mold: GoalMold { GoalMold.mold(for: category, text: text) }
    private var pillar: Pillar { category.pillar ?? keepsake }
    private var unit: String {
        let typed = customUnit.trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? pick ?? "" : typed
    }
    private var action: String { mold.action(subject: subject, unit: unit) }

    private var canContinue: Bool {
        switch step {
        case 0: !text.trimmingCharacters(in: .whitespaces).isEmpty
        default: !action.isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Group {
                switch step {
                case 0: goalStep
                case 1: sessionStep
                default: rhythmStep
                }
            }
            .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
            .padding(.top, 22)
            preview
                .padding(.top, 18)
            footer
                .padding(.top, 20)
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 22)
        .frame(width: 440)
        .foregroundStyle(GrainUI.ink)
        .disabled(confirmsDiscard)
        .overlay { if confirmsDiscard { discardCard } }
        .background(GrainUI.parchment)
        .background { OutsideClickReader(onClick: askToClose) }
        .animation(.easeOut(duration: 0.15), value: confirmsDiscard)
        .environment(\.colorScheme, .light)
        .onAppear { focus = step == 0 ? .goal : .subject }
        .onChange(of: text) {
            if !categoryChosen { choose(Self.category(for: text, fallback: keepsake)) }
        }
    }

    // MARK: Steps

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Break down a goal")
                .font(.system(size: 22, weight: .regular, design: .serif))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text("\(step + 1) of \(Self.stepCount)")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(GrainUI.ink.opacity(0.45))
                .accessibilityLabel("Step \(step + 1) of \(Self.stepCount)")
            DismissButton(action: askToClose)
                .keyboardShortcut(confirmsDiscard ? nil : .cancelAction)
                .padding(.leading, 6)
                .padding(.trailing, -6)
        }
    }

    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            MoldField(prompt: "What do you want to do?", example: "Read more", text: $text)
                .focused($focus, equals: .goal)
            VStack(alignment: .leading, spacing: 8) {
                MoldPrompt("Category")
                HStack(spacing: 16) {
                    ForEach(MoldCategory.allCases) { option in
                        MoldOption(title: option.title, dot: option.pillar?.color, isSelected: category == option) {
                            categoryChosen = true
                            choose(option)
                        }
                    }
                }
            }
            // Keeps its place, so nothing jumps while the category follows the typing.
            VStack(alignment: .leading, spacing: 8) {
                MoldPrompt("Which charm should it drop?")
                HStack(spacing: 16) {
                    ForEach(MoldCategory.allCases.compactMap(\.pillar)) { option in
                        MoldOption(title: option.title, dot: option.color, isSelected: keepsake == option) { keepsake = option }
                    }
                }
            }
            .opacity(category == .custom ? 1 : 0)
            .disabled(category != .custom)
            .accessibilityHidden(category != .custom)
        }
    }

    private var sessionStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            MoldField(prompt: mold.subjectPrompt, example: mold.subjectExample, text: $subject)
                .focused($focus, equals: .subject)
            VStack(alignment: .leading, spacing: 8) {
                MoldPrompt(mold.unitPrompt)
                HStack(spacing: 16) {
                    ForEach(mold.unitPicks, id: \.self) { option in
                        MoldOption(title: option, isSelected: unit == option) {
                            // Custom's size is optional, so there a second click takes it back.
                            pick = mold.id == .custom && unit == option ? nil : option
                            customUnit = ""
                        }
                    }
                }
                MoldLineField(example: "Or type your own", text: $customUnit)
                    .focused($focus, equals: .unit)
                    .accessibilityLabel("Your own session size")
                    .padding(.top, 4)
            }
        }
    }

    private var rhythmStep: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 8) {
                        MoldPrompt("How many times a week?")
                        HStack(spacing: 11) {
                            ForEach(1...7, id: \.self) { count in
                                MoldOption(title: "\(count)×", isSelected: times == count) {
                                    times = count
                                    if days.count != count { days = [] }
                                }
                                .accessibilityLabel(count == 1 ? "Once a week" : "\(count) times a week")
                            }
                        }
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .leading, spacing: 8) {
                        MoldPrompt("On which days?")
                        DaysPicker(days: $days, size: 13)
                            .padding(.top, 2)
                            .onChange(of: days) { _, new in if !new.isEmpty { times = new.count } }
                    }
                }
                Text(days.isEmpty ? "It waits in Today until the week’s count is met." : "It shows up in Today on those days.")
                    .font(.system(size: 12))
                    .foregroundStyle(GrainUI.ink.opacity(0.55))
                    .padding(.top, 2)
            }
            if let firstStep = mold.firstStepSuggestion {
                Button { addsFirstStep.toggle() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Checkbox(isOn: addsFirstStep, color: pillar.color)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Add a first step to Today")
                                .font(.system(size: 13))
                                .foregroundStyle(GrainUI.ink.opacity(0.88))
                            Text("\(firstStep), just once")
                                .font(.system(size: 12))
                                .foregroundStyle(GrainUI.ink.opacity(0.55))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(addsFirstStep ? "On" : "Off")
            }
        }
    }

    /// The goal as a sentence, live from step 2 on.
    private var preview: some View {
        let isReady = step > 0 && !action.isEmpty
        return VStack(alignment: .leading, spacing: 14) {
            Rectangle().fill(GrainUI.ink.opacity(0.10)).frame(height: 0.5)
            Text(isReady ? Self.sentence(action: action, times: times, days: days)
                 : step == 0 ? "Next, two short questions make it concrete." : "This week, I will…")
                .font(.system(size: 17, weight: .regular, design: .serif))
                .foregroundStyle(GrainUI.ink.opacity(isReady ? 0.9 : 0.4))
                .lineSpacing(3)
                .lineLimit(3)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading)
        }
    }

    static func sentence(action: String, times: Int, days: Set<Int> = []) -> String {
        "This week, I will \(action.lowercasedFirst), \(times == 1 ? "1 time" : "\(times) times") (\(Weekdays.spelledOut(days)))."
    }

    private var footer: some View {
        HStack(spacing: 18) {
            if step > 0 {
                quietButton("Back") { go(to: step - 1) }
            }
            Spacer()
            PrimaryButton(title: step == Self.stepCount - 1 ? saveTitle : "Continue", compact: true, action: advance)
                .keyboardShortcut(confirmsDiscard || !returnContinues ? nil : .defaultAction)
                .disabled(!canContinue)
                .opacity(canContinue ? 1 : 0.7)
        }
    }

    private func quietButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GrainUI.ink.opacity(0.6))
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "Are you sure?", over the faded form.
    private var discardCard: some View {
        ZStack {
            GrainUI.parchment.opacity(0.75)
                .contentShape(Rectangle())
                .onTapGesture {}
            VStack(spacing: 6) {
                Text("Discard this goal?")
                    .font(.system(size: 18, weight: .regular, design: .serif))
                    .foregroundStyle(GrainUI.ink)
                Text("What you’ve filled in won’t be saved.")
                    .font(.system(size: 12))
                    .foregroundStyle(GrainUI.ink.opacity(0.6))
                HStack(spacing: 18) {
                    quietButton("Discard") { dismiss() }
                    PrimaryButton(title: "Keep going", compact: true, action: keepGoing)
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                shape.fill(GrainUI.parchment)
                    .overlay { shape.strokeBorder(GrainUI.ink.opacity(0.12), lineWidth: 0.5) }
                    .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
            }
            .background {
                Button("", action: keepGoing)
                    .keyboardShortcut(.cancelAction)
                    .hidden()
            }
        }
        .transition(.opacity)
        .accessibilityAddTraits(.isModal)
    }

    /// With nothing typed yet there's nothing to lose, so it just closes.
    private func askToClose() {
        if step == 0, text.trimmingCharacters(in: .whitespaces).isEmpty { return dismiss() }
        focus = nil
        confirmsDiscard = true
    }

    private func keepGoing() {
        confirmsDiscard = false
        // Once the form is enabled again, back to writing.
        DispatchQueue.main.async { focus = step == 0 ? .goal : step == 1 ? .subject : nil }
    }

    // MARK: Moving along

    private func advance() {
        guard canContinue else { return }
        if step < Self.stepCount - 1 { return go(to: step + 1) }
        onSave(ShapedGoal(title: action, pillar: pillar, target: times, days: days,
                          firstStep: addsFirstStep ? mold.firstStepSuggestion : nil))
        dismiss()
    }

    private func go(to next: Int) {
        if next == 1 { prepare() }
        step = next
        focus = switch next {
        case 0: .goal
        case 1: .subject
        default: nil
        }
    }

    /// Fills in the prompts for the goal, unless they already are.
    private func prepare() {
        let mold = mold
        let key = Prepared(text: text, mold: mold.id)
        guard prepared != key else { return }
        prepared = key
        subject = Self.startingSubject(mold, text: text)
        pick = Self.startingPick(mold)
        customUnit = ""
        times = mold.defaultTimesPerWeek
        days = []
        addsFirstStep = false
    }

    private func choose(_ new: MoldCategory) {
        category = new
        if let pillar = new.pillar { keepsake = pillar }
    }

    /// Where the words point; Custom when they point nowhere, and the fallback while nothing is typed.
    private static func category(for text: String, fallback: Pillar) -> MoldCategory {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return MoldCategory(fallback) }
        return GoalMold.matching(text)?.category ?? .custom
    }

    /// A goal that's already clear is kept as Custom's session; a vague one is left for the prompt to answer.
    private static func startingSubject(_ mold: GoalMold, text: String) -> String {
        if mold.id == .custom, !GoalText(text).isVague { return text.trimmingCharacters(in: .whitespaces) }
        return mold.subject(from: text)
    }

    private static func startingPick(_ mold: GoalMold) -> String? {
        mold.id == .custom ? nil : mold.unitPicks.first
    }
}

extension GoalStore {
    /// Adds a goal from the mold: a weekly goal on its days (or any day), plus its first step in Today if there is one.
    func add(_ goal: ShapedGoal) {
        addWeekly(title: goal.title, pillar: goal.pillar, target: goal.target, scheduledDays: goal.days)
        if let firstStep = goal.firstStep { addDaily(title: firstStep, pillar: goal.pillar) }
    }
}

// MARK: - The hint under a goal field

/// Shown under a goal field while its text is vague: one quiet line, a few concrete rewords, and the way into the
/// mold. It waits for a pause in typing before appearing, and leaves at once when the goal is clear.
struct VagueGoalNudge: View {
    let text: String
    /// A reword was picked, with the pillar it belongs to (nil for Custom).
    let onReword: (String, Pillar?) -> Void
    let onBreakDown: (GoalMold.Key) -> Void
    @State private var hint: VagueGoalHint?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let hint {
                Text(hint.message)
                    .font(.system(size: 11))
                    .foregroundStyle(GrainUI.ink.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { rewords(hint) }
                    VStack(alignment: .leading, spacing: 5) { rewords(hint) }
                }
                TextLink(title: "Break it down →") { onBreakDown(hint.moldKey) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity)
        .task(id: text) {
            let new = GoalVaguenessDetector.hint(for: text)
            if new != nil, hint == nil {
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            }
            withAnimation(.easeOut(duration: 0.18)) { hint = new }
        }
    }

    private func rewords(_ hint: VagueGoalHint) -> some View {
        ForEach(hint.suggestions, id: \.self) { suggestion in
            RewordButton(title: suggestion) { onReword(suggestion, GoalMold.mold(hint.moldKey).category.pillar) }
        }
    }

    private struct RewordButton: View {
        let title: String
        let action: () -> Void
        @State private var isHovering = false

        var body: some View {
            Button(action: action) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GrainUI.ink.opacity(isHovering ? 0.95 : 0.75))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(GrainUI.ink.opacity(isHovering ? 0.09 : 0.05))
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovering)
            .help("Use “\(title)” instead")
        }
    }
}

/// A small text button in forest green, underlined on hover.
struct TextLink: View {
    let title: String
    var size: CGFloat = 11
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(GrainUI.forest.opacity(isHovering ? 1 : 0.85))
                .underline(isHovering, color: GrainUI.forest.opacity(0.5))
                .lineLimit(1)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

// MARK: - Pieces

private struct MoldPrompt: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(GrainUI.ink.opacity(0.6))
    }
}

/// A question with a line to write the answer on.
private struct MoldField: View {
    let prompt: String
    let example: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            MoldPrompt(prompt)
            MoldLineField(example: example, text: $text, size: 15)
                .accessibilityLabel(prompt)
        }
    }
}

private struct MoldLineField: View {
    let example: String
    @Binding var text: String
    var size: CGFloat = 13

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.plain)
            .paperPlaceholder(example, isShown: text.isEmpty)
            .font(.system(size: size))
            .foregroundStyle(GrainUI.ink)
            .padding(.bottom, 6)
            .overlay(alignment: .bottom) {
                Rectangle().fill(GrainUI.ink.opacity(0.18)).frame(height: 0.5)
            }
    }
}

extension View {
    /// A placeholder in faded ink: macOS draws a field's own prompt in the system gray, too dark on parchment.
    func paperPlaceholder(_ text: String, isShown: Bool) -> some View {
        overlay(alignment: .leading) {
            Text(text)
                .foregroundStyle(GrainUI.ink.opacity(0.38))
                .lineLimit(1)
                .opacity(isShown ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A plain text option: the choice shows as weight and a thin underline, like the sidebar's day picker.
private struct MoldOption: View {
    let title: String
    var dot: Color?
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.vertical, 4)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(GrainUI.ink.opacity(isSelected ? 0.6 : 0)).frame(height: 1)
                    }
            }
            .foregroundStyle(GrainUI.ink.opacity(isSelected ? 0.95 : (isHovering ? 0.75 : 0.55)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
