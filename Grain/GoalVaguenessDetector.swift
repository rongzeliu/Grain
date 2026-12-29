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
        guard words.count > 1, let first = words.first else { return false }
        return Self.errandVerbs.contains(first) || Self.errandPhrases.contains { padded.hasPrefix(" \($0) ") }
    }

    var isVague: Bool {
        guard !words.isEmpty, !isMeasured, !isErrand else { return false }
        if contains(any: Self.broadPhrases) { return true }
        // A bare activity with nothing to say how much: "Exercise", "Practice guitar". Longer goals usually carry
        // their own detail, so they pass.
        return words.count <= 3 && (GoalMold.matching(words.joined(separator: " ")) != nil || contains(any: Self.bareActivities))
    }

    private static let broadPhrases = [
        "more", "less", "better", "regularly", "consistently", "often", "get into", "work on", "start", "try", "improve",
        "healthy", "healthier", "stronger", "fitter", "get fit", "get good", "learn to", "in shape",
    ]
    /// Activities without a mold of their own that still need a size.
    private static let bareActivities = ["meditate", "meditation", "sleep"]
    private static let numberWords: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "twenty", "thirty", "half", "once", "twice",
    ]
    private static let timeUnits: Set<String> = ["min", "mins", "minute", "minutes", "hour", "hours", "hr", "hrs", "sec", "secs", "seconds"]
    private static let units: Set<String> = [
        "km", "kilometer", "kilometers", "mile", "miles", "meters", "lap", "laps", "steps", "rep", "reps", "sets", "page", "pages",
        "chapter", "chapters", "unit", "lesson", "lessons", "word", "words", "song", "songs", "problems",
    ]
    private static let errandVerbs: Set<String> = [
        "buy", "order", "pay", "pick", "call", "email", "text", "book", "return", "renew", "cancel", "schedule", "submit",
    ]
    private static let errandPhrases = ["walk the dog", "walk dog", "run errands", "run to", "read email", "read emails"]
}
