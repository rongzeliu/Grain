//
//  GoalMolds.swift
//  Grain
//

import Foundation

/// What a mold is filed under: one of the four pillars, or Custom for everything that fits none of them.
nonisolated enum MoldCategory: String, CaseIterable, Identifiable {
    case fitness, academic, creative, projects, custom

    var id: String { rawValue }

    init(_ pillar: Pillar) {
        switch pillar {
        case .fitness: self = .fitness
        case .academic: self = .academic
        case .creative: self = .creative
        case .projects: self = .projects
        }
    }

    /// The pillar it stands for; nil for Custom, where the keepsake is chosen separately.
    var pillar: Pillar? {
        switch self {
        case .fitness: .fitness
        case .academic: .academic
        case .creative: .creative
        case .projects: .projects
        case .custom: nil
        }
    }

    var title: String { pillar?.title ?? "Custom" }
}

/// Turns a broad goal into one concrete session with two short prompts: what it's about, and how big one session is.
/// All of it is the static data below; adding a mold means adding an entry to `all`.
nonisolated struct GoalMold: Identifiable, Equatable {
    enum Key: String {
        case reading, movement, study, music, making, story, writing, project, custom
    }

    /// Ready-made rewords for goals that mention one of `keywords` (empty matches anything).
    struct Reword: Equatable {
        var keywords: [String] = []
        let suggestions: [String]
    }

    let id: Key
    let category: MoldCategory
    /// Words that point at this mold on their own ("guitar").
    let keywords: [String]
    /// Words that only point here when no mold's own keywords match ("practice").
    var looseKeywords: [String] = []

    let subjectPrompt: String
    let subjectExample: String
    let unitPrompt: String
    let unitPicks: [String]
    var defaultTimesPerWeek = 3
    /// A one-off starter task that makes the first session easy to begin.
    var firstStepSuggestion: String?

    /// How the action reads, with "{subject}" and "{unit}". A length of time ("20 min") and a count ("1 chapter")
    /// need different sentences, and each has a version for when the subject is left empty.
    let timed: String
    let timedAlone: String
    let counted: String
    let countedAlone: String

    /// Checked in order; without a match, suggestions are built from the goal's own words and `unitPicks`.
    var rewords: [Reword] = []

    /// The concrete action, e.g. "Read 15 pages of Dune". Empty while there isn't enough to say.
    func action(subject: String, unit: String) -> String {
        let subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        // Custom's subject already is the whole session, so its size is optional.
        if unit.isEmpty { return id == .custom ? subject.capitalizedFirst : "" }
        if id == .custom, subject.isEmpty { return "" }
        let isTime = GoalText(unit).isLengthOfTime
        let template = switch (isTime, subject.isEmpty) {
        case (true, false): timed
        case (true, true): timedAlone
        case (false, false): counted
        case (false, true): countedAlone
        }
        // Filled in one pass, so braces typed by the user are never treated as a placeholder.
        return template.components(separatedBy: "{unit}")
            .map { $0.components(separatedBy: "{subject}").joined(separator: subject) }
            .joined(separator: unit)
            .capitalizedFirst
    }

    /// The part of a broad goal worth carrying into the subject field: "Get better at piano" gives "piano",
    /// "Read more" gives nothing.
    func subject(from text: String) -> String {
        if id == .custom { return "" }
        if id == .movement {
            let goal = GoalText(text)
            return Self.movements.first { goal.contains(any: $0.keywords) }?.action ?? ""
        }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        func isFiller(_ word: String) -> Bool {
            let bare = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
            return bare.isEmpty || Self.fillers.contains(bare)
        }
        while let first = words.first, isFiller(first) { words.removeFirst() }
        while let last = words.last, isFiller(last) { words.removeLast() }
        return words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters)
    }

    /// Two or three concrete ways to say a vague goal.
    func suggestions(for text: String) -> [String] {
        let goal = GoalText(text)
        if let match = rewords.first(where: { $0.keywords.isEmpty || goal.contains(any: $0.keywords) }) {
            return match.suggestions
        }
        let subject = subject(from: text)
        return unitPicks.prefix(2).map { action(subject: subject, unit: $0) }
    }
}

// MARK: - Matching

nonisolated extension GoalMold {
    static func mold(_ key: Key) -> GoalMold { all.first { $0.id == key }! }

    /// The mold a goal's own words point at, or nil when none do.
    static func matching(_ text: String) -> GoalMold? {
        let goal = GoalText(text)
        guard !goal.isErrand else { return nil }
        // Reading a poem or a book about art is still reading.
        if let verb = goal.words.first, ["read", "reading"].contains(verb) { return mold(.reading) }
        if let match = all.first(where: { goal.contains(any: $0.keywords) }) { return match }
        // "Learn to cook" is something to do, not a subject to study.
        return goal.contains("learn to") ? nil : all.first { goal.contains(any: $0.looseKeywords) }
    }

    /// The mold for a chosen category: the one the words point at if it belongs there, otherwise the category's own.
    static func mold(for category: MoldCategory, text: String) -> GoalMold {
        if let match = matching(text), match.category == category { return match }
        return switch category {
        case .fitness: mold(.movement)
        case .academic: mold(.study)
        case .creative: mold(.making)
        case .projects: mold(.project)
        case .custom: mold(.custom)
        }
    }

    /// Kinds of movement, and how each reads as an action.
    private static let movements: [(keywords: [String], action: String)] = [
        (["run", "running", "jog", "jogging"], "Run"),
        (["walk", "walking", "walks"], "Walk"),
        (["swim", "swimming"], "Swim"),
        (["bike", "biking", "cycle", "cycling"], "Cycle"),
        (["yoga"], "Do yoga"),
        (["stretch", "stretching"], "Stretch"),
        (["lift", "lifting", "weights"], "Lift weights"),
        (["gym"], "Go to the gym"),
    ]

    /// Words trimmed off both ends of a goal when looking for its subject.
    private static let fillers: Set<String> = [
        "a", "an", "at", "back", "be", "better", "bit", "book", "books", "build", "code", "coding", "consistently", "create", "creating", "creative", "daily",
        "day", "do", "draw", "drawing", "each", "every", "finish", "for", "get", "good", "i", "improve", "in", "into",
        "learn", "learning", "less", "make", "month", "more", "of", "often", "on", "paint", "painting", "play", "playing",
        "practice", "practicing", "practise", "read", "reading", "regularly", "review", "reviewing", "ship", "sketch", "sketching", "some",
        "start", "study", "studying", "the", "to", "try", "up", "want", "week", "with", "work", "working", "write", "writing",
    ]
}

// MARK: - The molds

nonisolated extension GoalMold {
    /// In matching order: the first mold whose keywords appear in the goal wins.
    static let all: [GoalMold] = [
        GoalMold(
            id: .music, category: .creative,
            keywords: ["guitar", "piano", "violin", "cello", "drums", "bass", "ukulele", "flute", "saxophone", "sing", "singing", "song", "songs", "music", "instrument"],
            looseKeywords: ["practice", "practicing", "practise"],
            subjectPrompt: "What will you practice?", subjectExample: "Guitar, piano",
            unitPrompt: "How much is one session?", unitPicks: ["15 min", "1 song", "1 chord change"],
            firstStepSuggestion: "Pick one song to start with",
            timed: "Practice {subject} for {unit}", timedAlone: "Practice for {unit}",
            counted: "Practice {unit} on {subject}", countedAlone: "Practice {unit}"),
        GoalMold(
            id: .story, category: .creative,
            keywords: ["story", "stories", "poem", "poems", "poetry", "novel", "lyrics", "songwriting", "screenplay", "journal", "journaling",
                       "write a book", "writing a book", "creative writing"],
            subjectPrompt: "What are you writing?", subjectExample: "A short story, a poem",
            unitPrompt: "How much is one session?", unitPicks: ["200 words", "1 page", "20 min"],
            firstStepSuggestion: "Open a blank page and give it a title",
            timed: "Work on {subject} for {unit}", timedAlone: "Write for {unit}",
            counted: "Write {unit} of {subject}", countedAlone: "Write {unit}",
            rewords: [Reword(keywords: ["journal", "journaling"], suggestions: ["Journal for 10 min", "Write 1 journal page"])]),
        GoalMold(
            id: .making, category: .creative,
            keywords: [
                "draw", "drawing", "drawings", "sketch", "sketches", "sketching", "sketchbook", "doodle", "doodling", "paint", "painting",
                "paintings", "watercolor", "watercolors", "watercolour", "watercolours", "art", "artwork", "illustrate", "illustration",
                "illustrations", "comic", "comics", "calligraphy", "lettering", "design", "designing", "photo", "photos", "photography",
                "filming", "video", "videos", "animate", "animation", "craft", "crafts", "crafting", "knit", "knitting", "crochet", "sew",
                "sewing", "embroider", "embroidery", "pottery", "ceramics", "sculpt", "sculpture", "origami", "collage", "woodworking",
                "dance", "dancing", "creative", "create", "creating",
            ],
            subjectPrompt: "What are you making?", subjectExample: "Watercolors, my sketchbook",
            unitPrompt: "How much is one session?", unitPicks: ["20 min", "1 sketch", "1 page"],
            firstStepSuggestion: "Set out your materials",
            timed: "Work on {subject} for {unit}", timedAlone: "Make something for {unit}",
            counted: "Finish {unit} of {subject}", countedAlone: "Finish {unit}",
            rewords: [Reword(keywords: ["draw", "drawing", "sketch", "sketching"], suggestions: ["Draw for 20 min", "Finish 1 sketch"]),
                      Reword(keywords: ["paint", "painting"], suggestions: ["Paint for 20 min", "Finish 1 small painting"]),
                      Reword(keywords: ["dance", "dancing"], suggestions: ["Dance for 20 min", "Learn 1 routine"]),
                      Reword(keywords: ["photo", "photos", "photography"], suggestions: ["Take 5 photos", "Edit 1 photo"])]),
        GoalMold(
            id: .writing, category: .projects,
            keywords: ["essay", "blog", "writing"],
            looseKeywords: ["write"],
            subjectPrompt: "What are you writing?", subjectExample: "My essay, a blog post",
            unitPrompt: "How much is one session?", unitPicks: ["200 words", "1 page", "20 min"],
            firstStepSuggestion: "Open a blank page and give it a title",
            timed: "Work on {subject} for {unit}", timedAlone: "Write for {unit}",
            counted: "Write {unit} of {subject}", countedAlone: "Write {unit}"),
        GoalMold(
            id: .project, category: .projects,
            keywords: ["code", "coding", "programming", "ship", "app", "website", "side project", "portfolio"],
            looseKeywords: ["build", "project", "projects"],
            subjectPrompt: "What are you working on?", subjectExample: "My portfolio site, an app",
            unitPrompt: "How much is one session?", unitPicks: ["1 small task", "30 min", "1 fix"],
            firstStepSuggestion: "Write down the next small task",
            timed: "Work on {subject} for {unit}", timedAlone: "Work on a project for {unit}",
            counted: "Finish {unit} for {subject}", countedAlone: "Finish {unit}"),
        GoalMold(
            id: .reading, category: .academic,
            keywords: ["read", "reading", "book", "books"],
            subjectPrompt: "Which book or topic?", subjectExample: "Dune, a history book",
            unitPrompt: "How much is one session?", unitPicks: ["15 pages", "1 chapter", "20 min"],
            firstStepSuggestion: "Pick out a book",
            timed: "Read {subject} for {unit}", timedAlone: "Read for {unit}",
            counted: "Read {unit} of {subject}", countedAlone: "Read {unit}"),
        GoalMold(
            id: .study, category: .academic,
            keywords: ["study", "studying", "exam", "exams", "homework", "math", "class", "course", "language", "spanish", "french"],
            looseKeywords: ["learn", "learning", "review", "revise"],
            subjectPrompt: "Which subject or class?", subjectExample: "Calculus, Spanish",
            unitPrompt: "How much is one session?", unitPicks: ["25 min", "1 chapter", "1 problem set"],
            firstStepSuggestion: "Gather your notes in one place",
            timed: "Study {subject} for {unit}", timedAlone: "Study for {unit}",
            counted: "Work through {unit} in {subject}", countedAlone: "Work through {unit}"),
        GoalMold(
            id: .movement, category: .fitness,
            keywords: ["run", "running", "jog", "jogging", "walk", "walking", "walks", "gym", "exercise", "exercising", "workout",
                       "workouts", "work out", "working out", "in shape", "fit", "fitter", "fitness", "stronger", "swim", "swimming", "bike", "biking",
                       "cycle", "cycling", "yoga", "stretch", "stretching", "lift", "lifting", "weights", "cardio"],
            looseKeywords: ["active", "healthy", "healthier"],
            subjectPrompt: "How will you move?", subjectExample: "Run, walk, lift weights",
            unitPrompt: "How much is one session?", unitPicks: ["20 min", "30 min", "3 km"],
            firstStepSuggestion: "Set out your workout clothes",
            timed: "{subject} for {unit}", timedAlone: "Work out for {unit}",
            counted: "{subject} {unit}", countedAlone: "Cover {unit}",
            rewords: [Reword(keywords: ["eat", "eating"], suggestions: ["Cook 1 meal at home", "Eat 2 pieces of fruit"]),
                      Reword(keywords: ["run", "running", "jog", "jogging"], suggestions: ["Run 20 min", "Run 3 km"]),
                      Reword(keywords: ["walk", "walking", "walks"], suggestions: ["Walk 20 min", "Walk 2 km"]),
                      Reword(keywords: ["exercise", "exercising", "workout", "workouts", "work out", "working out", "in shape", "fit", "fitter",
                                        "fitness", "stronger", "cardio", "active", "healthy", "healthier"],
                             suggestions: ["30 min walk", "Run 3 km"])]),
        GoalMold(
            id: .custom, category: .custom, keywords: [],
            subjectPrompt: "What does one finished session look like?", subjectExample: "Tidy one shelf",
            unitPrompt: "How long or how many? (optional)", unitPicks: ["10 min", "20 min", "30 min"],
            timed: "{subject} for {unit}", timedAlone: "",
            counted: "{subject} ({unit})", countedAlone: "",
            rewords: [Reword(keywords: ["sleep"], suggestions: ["Lights out by 11 pm", "No phone for 30 min before bed"]),
                      Reword(keywords: ["phone", "screen", "scroll", "scrolling"], suggestions: ["No phone for 1 hour", "Phone away by 10 pm"]),
                      Reword(keywords: ["meditate", "meditation"], suggestions: ["Meditate for 5 min", "Take 10 slow breaths"]),
                      Reword(suggestions: ["Spend 10 min on it", "Finish 1 small part"])]),
    ]
}

nonisolated extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }

    /// For the middle of a sentence: "Read 15 pages" becomes "read 15 pages", while "NASA" and "I" stay as they are.
    var lowercasedFirst: String {
        let second = dropFirst().first
        guard let second, second.isLowercase else { return self }
        return prefix(1).lowercased() + dropFirst()
    }
}
