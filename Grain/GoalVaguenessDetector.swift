//
//  GoalVaguenessDetector.swift
//  Grain
//

import Foundation

/// A gentle, never blocking note about a goal that's hard to call done.
nonisolated struct VagueGoalHint: Equatable {
    let message: String
    /// Two or three concrete ways to say it.
    let suggestions: [String]
    /// The mold "Break it down" opens with.
    let moldKey: GoalMold.Key
}

/// Spots goals that will be hard to tick off ("Read more", "Exercise"). Plain word matching on this Mac: nothing is
/// sent anywhere, learned or stored. It would rather miss a vague goal than nag about a clear one, so an ordinary
/// to-do ("Call the dentist") passes even without a number.
nonisolated enum GoalVaguenessDetector {
    static let message = "A little vague. Adding a size or count makes it easier to actually do."

    static func hint(for text: String) -> VagueGoalHint? {
        let goal = GoalText(text)
        guard goal.isVague else { return nil }
        let mold = GoalMold.matching(text) ?? .mold(.custom)
        return VagueGoalHint(message: message, suggestions: mold.suggestions(for: text), moldKey: mold.id)
    }
}

/// A goal's words, normalized for matching.
nonisolated struct GoalText {
    let words: [String]
    /// Words joined and padded with spaces, so phrases match only on whole words.
    private let padded: String

    init(_ text: String) {
        words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        padded = " " + words.joined(separator: " ") + " "
    }

    func contains(_ phrase: String) -> Bool { padded.contains(" \(phrase) ") }
    func contains(any phrases: [String]) -> Bool { phrases.contains(where: contains) }

    /// Has a number or a unit, so there's a point where it's done.
    var isMeasured: Bool {
        words.contains { word in
            word.contains(where: \.isNumber) || Self.numberWords.contains(word) || Self.units.contains(word)
                || Self.timeUnits.contains(word)
        }
    }

    /// "20 min", "half an hour": a duration, as opposed to a count ("1 chapter").
    var isLengthOfTime: Bool {
        words.contains { word in
            // "20min" and "1h" too
            let unit = String(word.drop(while: \.isNumber))
            return Self.timeUnits.contains(unit) || (unit != word && ["h", "m"].contains(unit))
        }
    }

    /// A one-off errand, where a bare verb is already clear ("Buy more milk", "Book a flight", "Walk the dog").
    var isErrand: Bool {
        guard words.count > 1, let first = words.first, !contains("pay attention") else { return false }
        return Self.errandVerbs.contains(first) || Self.errandPhrases.contains { padded.hasPrefix(" \($0) ") }
    }

    var isVague: Bool {
        guard let last = words.last, !isMeasured else { return false }
        // "Call my parents more" is a wish, not an errand.
        if isErrand { return Self.wishfulEndings.contains(last) }
        if contains(any: Self.broadPhrases) { return true }
        // "Be kinder", "Stop procrastinating", "Practice public speaking": nothing in them says when they're done.
        if words.count > 1, Self.openEndedVerbs.contains(words[0]) { return true }
        // The words that say something: "Go to the gym" is as bare as "Gym".
        let telling = words.filter { !Self.quietWords.contains($0) }
        // One word is an activity with no size ("Skincare"), unless it's a chore that's simply done or not.
        if telling.count <= 1 { return !Self.oneWordChores.contains(last) }
        if Self.bareGoals.contains(telling.joined(separator: " ")) { return true }
        // A bare activity with nothing to say how much: "Exercise", "Practice guitar". Longer goals usually carry
        // their own detail, so they pass.
        return telling.count <= 3 && (GoalMold.matching(words.joined(separator: " ")) != nil || contains(any: Self.bareActivities))
    }

    private static let broadPhrases = [
        "more", "less", "better", "regularly", "consistently", "often", "get into", "work on", "start", "try", "improve",
        "healthy", "healthier", "stronger", "fitter", "get fit", "get good", "learn to", "in shape",
        "harder", "earlier", "early", "lose weight", "drink water", "make progress", "productive", "organized", "organised", "save money",
        "spend time", "take care of", "catch up", "keep up", "apply to jobs", "find a job", "get a job", "internship", "social media", "stress",
        "procrastinating", "mindful", "focus on", "as much as", "habit", "habits",
        "train for", "organize", "organise", "keep my", "reach out", "hustle", "fewer", "cut down", "cut back",
        "life together", "pay attention", "prepare for", "get ready for", "eat clean", "gain weight", "make money", "have fun",
    ]
    private static let wishfulEndings: Set<String> = ["more", "less", "better", "often", "regularly", "consistently"]
    private static let oneWordChores: Set<String> = [
        "laundry", "dishes", "groceries", "trash", "recycling", "vacuum", "mop", "dust", "floss", "vitamins", "meds", "medication", "shower", "dentist",
        "doctor", "haircut", "taxes", "rent", "church", "therapy", "bank", "store", "vote",
    ]
    private static let openEndedVerbs: Set<String> = [
        "be", "become", "stop", "quit", "reduce", "avoid", "grow", "increase", "practice", "practise", "learn", "master", "explore", "develop",
        "maintain", "stay",
    ]
    private static let quietWords: Set<String> = ["a", "an", "the", "my", "to", "go", "do", "some", "i", "and", "with", "for", "at", "of", "on"]
    /// Whole goals that are only an activity ("Cook"); with anything more to them ("Cook dinner") they're clear.
    private static let bareGoals: Set<String> = [
        "get abs", "meal prep", "clean", "clean room", "clean house", "clean apartment", "clean up", "tidy", "tidy up", "declutter", "cook", "cooking", "bake", "baking", "garden",
        "gardening", "network", "networking", "socialize", "socialise", "focus", "relax", "rest", "unwind", "pray", "prayer", "self care", "selfcare",
        "leetcode", "play chess", "chess", "chores", "budget", "budgeting", "diet", "water", "hydrate", "think", "plan", "planning", "research",
        "job search", "job hunt", "play", "games", "volunteer", "travel", "see friends", "see family", "family", "friends", "play outside",
    ]
    /// Activities without a mold of their own that still need a size.
    private static let bareActivities = ["meditate", "meditation", "sleep"]
    private static let numberWords: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "twenty", "thirty", "half", "once", "twice",
    ]
    private static let timeUnits: Set<String> = ["min", "mins", "minute", "minutes", "hour", "hours", "hr", "hrs", "sec", "secs", "seconds"]
    /// One of something ("Read a chapter"). Without a number, several of them ("Write songs") still has no end.
    private static let units: Set<String> = [
        "km", "kilometer", "mile", "lap", "rep", "page", "chapter", "unit", "lesson", "word", "song", "couple", "few",
    ]
    private static let errandVerbs: Set<String> = [
        "attend", "buy", "order", "pay", "pick", "call", "email", "text", "book", "return", "renew", "cancel", "schedule", "submit",
    ]
    private static let errandPhrases = ["walk the dog", "walk dog", "run errands", "run to", "sign up", "hand in", "read email", "read emails"]
}
