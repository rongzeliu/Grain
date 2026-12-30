//
//  MonthReview.swift
//  Grain
//

import Foundation

/// How one weekly goal stood when its week ended, kept so the month's brief can say what fell short.
nonisolated struct WeekRecord: Codable, Equatable {
    let goalID: UUID
    let title: String
    let pillar: Pillar
    /// ISO week, e.g. 2026-W52.
    let weekID: String
    /// The month (yyyy-MM) the week's Sunday falls in: a week split across two months counts once, when it's complete.
    let monthID: String
    let target: Int
    let done: Int

    var missed: Int { max(0, target - done) }
}

/// A weekly goal with its finished weeks since the last review.
nonisolated struct GoalReview: Identifiable, Equatable {
    let goal: WeeklyGoal
    let records: [WeekRecord]
    /// It was replaced with a smaller goal this week: the records are about what it used to be.
    let isReplaced: Bool

    var id: UUID { goal.id }
    /// Sessions done toward the plan (extra ones in a week don't make up for another week).
    var done: Int { records.reduce(0) { $0 + min($1.done, $1.target) } }
    var planned: Int { records.reduce(0) { $0 + $1.target } }
    var missed: Int { records.reduce(0) { $0 + $1.missed } }

    /// Short in at least half of two or more weeks: a pattern, not one bad week.
    var keepsSlipping: Bool {
        let short = records.filter { $0.missed > 0 }.count
        return !isReplaced && records.count >= 2 && short * 2 >= records.count
    }

    /// A weekly target close to what actually got done, when the goal keeps slipping and that's a smaller one.
    var suggestedTarget: Int? {
        guard keepsSlipping else { return nil }
        let average = Int((Double(done) / Double(records.count)).rounded(.up))
        let suggestion = max(GoalStore.targetRange.lowerBound, average)
        return suggestion < goal.targetCount ? suggestion : nil
    }
}

nonisolated extension GoalReview {
    /// What the brief says about the goal itself: that it's hard to call done, or how a smaller one could read.
    enum Advice: Equatable {
        case vague(example: String)
        case smaller(example: String?)
        /// Not plainly vague, but nothing in it says how much.
        case unsized
    }

    /// Every vague goal gets a word, even one that went well or has no weeks yet; a clear one only if it keeps slipping.
    var advice: Advice? {
        if let hint = GoalVaguenessDetector.hint(for: goal.title), let example = hint.suggestions.first { return .vague(example: example) }
        guard keepsSlipping else { return nil }
        return GoalText(goal.title).isMeasured ? .smaller(example: SmallerGoal.title(for: goal.title)) : .unsized
    }
}

/// Rewrites a measured goal at about half its size: "Run 20 min" becomes "Run 10 min".
nonisolated enum SmallerGoal {
    /// Where a smaller number would mean something else, or more work: "Phone away by 10", "At most 2 coffees".
    private static let limits = ["no", "max", "maximum", "limit", "under", "less", "fewer", "only", "at most", "within", "by", "before", "after", "until"]
    private static let shortUnits: Set<String> = ["min", "minute", "km", "mi", "hr", "h", "m"]

    /// Nil when there's no amount to halve ("Read 1 chapter").
    static func title(for title: String) -> String? {
        guard !GoalText(title).contains(any: limits),
              let match = title.firstMatch(of: /(?<before>^|[\s(])(?<count>[0-9]{1,4})(?<gap> ?)(?<unit>[A-Za-z]+)/),
              let count = Int(match.count), count > 0 else { return nil }
        let unit = String(match.unit), lower = unit.lowercased()
        let smaller: String
        if count == 1 {
            guard ["hour", "hr", "h"].contains(lower) else { return nil }
            smaller = "30 min"
        } else {
            guard (lower.count > 1 && lower.hasSuffix("s")) || shortUnits.contains(lower) else { return nil }
            // Round numbers for bigger amounts: 25 becomes 15, not 13.
            let half = count >= 15 ? Int((Double(count) / 10).rounded()) * 5 : (count + 1) / 2
            guard let word = half == 1 ? singular(unit) : unit else { return nil }
            smaller = "\(half)\(match.gap)\(word)"
        }
        return title.replacingCharacters(in: match.range, with: match.before + smaller)
    }

    private static func singular(_ word: String) -> String? {
        let lower = word.lowercased()
        if !lower.hasSuffix("s") { return word }
        if lower.hasSuffix("ies") { return nil }
        return String(word.dropLast(["sses", "ches", "shes", "xes"].contains(where: lower.hasSuffix) ? 2 : 1))
    }
}

/// Tasks done per pillar, this month and over every month.
struct PillarTotals: Equatable {
    var month: [Pillar: Int]
    var allTime: [Pillar: Int]
}

extension CalendarDay {
    /// The month (yyyy-MM) that the Sunday ending `dayKey`'s week falls in.
    static func weekEndMonthID(forDay dayKey: String) -> String {
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        let utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else {
            return String(dayKey.prefix(7))
        }
        let weekday = calendar.component(.weekday, from: date)
        let sunday = calendar.date(byAdding: .day, value: weekday == 1 ? 0 : 8 - weekday, to: date) ?? date
        return CalendarDay(sunday, timeZone: utc).monthID
    }

    /// The month before `monthID` (yyyy-MM).
    static func monthID(before monthID: String) -> String {
        let parts = monthID.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return monthID }
        return parts[1] == 1 ? String(format: "%04d-12", parts[0] - 1) : String(format: "%04d-%02d", parts[0], parts[1] - 1)
    }
}
