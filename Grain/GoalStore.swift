//
//  GoalStore.swift
//  Grain
//

import AppKit
import Foundation
import Observation
import OSLog
import SwiftUI
import simd

/// The four life areas a goal can belong to. Each drops its own keepsake into the jar.
nonisolated enum Pillar: String, Codable, CaseIterable, Identifiable {
    case projects
    case fitness
    case academic
    case creative

    var id: String { rawValue }

    var title: String {
        switch self {
        case .projects: "Projects"
        case .fitness: "Fitness"
        case .academic: "Academic"
        case .creative: "Creative"
        }
    }

    /// The 3D keepsake a completed goal drops into the jar.
    var item: JarItem {
        switch self {
        case .projects: .code
        case .fitness: .dumbell
        case .academic: .book
        case .creative: .piano
        }
    }

    /// Muted, earthy accent used for the pillar's dot and progress.
    var color: Color { Color(nsColor: nsColor) }

    /// The same accent for SceneKit (the shelf jars' mini keepsakes).
    var nsColor: NSColor {
        switch self {
        case .projects: NSColor(srgbRed: 0.72, green: 0.46, blue: 0.36, alpha: 1)  // clay
        case .fitness: NSColor(srgbRed: 0.52, green: 0.60, blue: 0.47, alpha: 1)   // sage
        case .academic: NSColor(srgbRed: 0.46, green: 0.54, blue: 0.61, alpha: 1)  // dusty slate
        case .creative: NSColor(srgbRed: 0.78, green: 0.62, blue: 0.37, alpha: 1)  // ochre
        }
    }
}

/// Weekday numbering follows `Calendar`: 1 = Sunday … 7 = Saturday.
nonisolated enum Weekdays {
    static let all: Set<Int> = Set(1...7)
    /// Monday-first display order.
    static let order = [2, 3, 4, 5, 6, 7, 1]

    static func letter(for weekday: Int) -> String {
        ["S", "M", "T", "W", "T", "F", "S"][(weekday - 1) % 7]
    }

    /// For the middle of a sentence: "any day", "every day" or "Mon, Wed, Fri".
    static func spelledOut(_ days: Set<Int>) -> String {
        if days.isEmpty { return "any day" }
        if days == all { return "every day" }
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return order.filter(days.contains).map { names[$0 - 1] }.joined(separator: ", ")
    }

    /// Short, quiet description of a schedule ("Daily", "Weekdays", "M W F"); nil for an Any-day goal.
    static func caption(for days: Set<Int>) -> String? {
        if days.isEmpty { return nil }
        if days == all { return "Daily" }
        if days == [2, 3, 4, 5, 6] { return "Weekdays" }
        if days == [1, 7] { return "Weekends" }
        return order.filter(days.contains).map(letter(for:)).joined(separator: " ")
    }
}

/// A one-off Today task or spontaneous win. Completed ones are cleared at the next day's rollover.
nonisolated struct DailyGoal: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var pillar: Pillar
    var isCompleted = false
    /// The jar item dropped when this goal was checked off.
    var spawnedItemID: UUID?
    /// Weekly goals whose count this check raised, so unchecking lowers exactly those.
    var countedWeeklyIDs: [UUID] = []
    /// The month-log entry this check recorded.
    var logEntryID: UUID?

    init(title: String, pillar: Pillar) {
        self.title = title
        self.pillar = pillar
    }

    // Fields added after the first release decode with defaults, so older state.json files still load.
    // (A legacy "schedule" key is read separately, in `GrainState`, to migrate repeating goals.)
    private enum CodingKeys: String, CodingKey { case id, title, pillar, isCompleted, spawnedItemID, countedWeeklyIDs, logEntryID }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        pillar = try c.decode(Pillar.self, forKey: .pillar)
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        spawnedItemID = try c.decodeIfPresent(UUID.self, forKey: .spawnedItemID)
        countedWeeklyIDs = try c.decodeIfPresent([UUID].self, forKey: .countedWeeklyIDs) ?? []
        logEntryID = try c.decodeIfPresent(UUID.self, forKey: .logEntryID)
    }
}

/// A scheduled weekly goal checked off in Today on a given day.
nonisolated struct TodayCheck: Codable, Equatable {
    /// Local day key (yyyy-MM-dd) it was checked on; a check from an earlier day no longer counts as checked.
    var day: String
    var spawnedItemID: UUID?
    /// Weekly goals (this one included) whose count the check raised.
    var countedWeeklyIDs: [UUID]
    /// The month-log entry this check recorded (optional: older files don't have it).
    var logEntryID: UUID?
}

nonisolated struct WeeklyGoal: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var pillar: Pillar
    var targetCount: Int
    /// Days it appears in Today (1 = Sun … 7 = Sat; all seven = daily). Empty means Any day: it appears in Today
    /// every day until the week's target is met.
    var scheduledDays: Set<Int> = []
    /// All sessions this week: logged here with +, plus Today checks of this pillar.
    var completedCount = 0
    /// Sessions logged with + (each dropped its own item); only these can be undone with −.
    var manualCount = 0
    /// One jar item per manual session, oldest first; − pops the last.
    var spawnedItemIDs: [UUID] = []
    /// Set while it's checked off in Today.
    var todayCheck: TodayCheck?
    /// Month-log entries of the manual sessions, oldest first; − removes the last.
    var manualLogEntryIDs: [UUID] = []
    /// The week it was created in (nil for goals saved before this was recorded). A goal in its first week never
    /// gets the "behind" nudge: added on a Sunday, it hasn't had a week yet.
    var createdWeekID: String?

    init(title: String, pillar: Pillar, targetCount: Int, scheduledDays: Set<Int> = []) {
        self.title = title
        self.pillar = pillar
        self.targetCount = targetCount
        self.scheduledDays = scheduledDays
    }

    func isScheduled(on weekday: Int) -> Bool { scheduledDays.contains(weekday) }

    func isChecked(on day: String) -> Bool { todayCheck?.day == day }

    private enum CodingKeys: String, CodingKey {
        case id, title, pillar, targetCount, scheduledDays, completedCount, manualCount, spawnedItemIDs, todayCheck, manualLogEntryIDs
        case createdWeekID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        pillar = try c.decode(Pillar.self, forKey: .pillar)
        targetCount = try c.decode(Int.self, forKey: .targetCount)
        scheduledDays = Set(try c.decodeIfPresent([Int].self, forKey: .scheduledDays) ?? []).intersection(Weekdays.all)
        completedCount = try c.decodeIfPresent(Int.self, forKey: .completedCount) ?? 0
        // Before auto-counting existed, every session was a manual one.
        manualCount = try c.decodeIfPresent(Int.self, forKey: .manualCount) ?? completedCount
        spawnedItemIDs = try c.decodeIfPresent([UUID].self, forKey: .spawnedItemIDs) ?? []
        todayCheck = try c.decodeIfPresent(TodayCheck.self, forKey: .todayCheck)
        manualLogEntryIDs = try c.decodeIfPresent([UUID].self, forKey: .manualLogEntryIDs) ?? []
        createdWeekID = try c.decodeIfPresent(String.self, forKey: .createdWeekID)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(pillar, forKey: .pillar)
        try c.encode(targetCount, forKey: .targetCount)
        try c.encode(scheduledDays.sorted(), forKey: .scheduledDays)
        try c.encode(completedCount, forKey: .completedCount)
        try c.encode(manualCount, forKey: .manualCount)
        try c.encode(spawnedItemIDs, forKey: .spawnedItemIDs)
        try c.encodeIfPresent(todayCheck, forKey: .todayCheck)
        try c.encode(manualLogEntryIDs, forKey: .manualLogEntryIDs)
        try c.encodeIfPresent(createdWeekID, forKey: .createdWeekID)
    }
}

/// One completed goal or logged session, kept for the month's archive.
nonisolated struct CompletedLogEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var pillar: Pillar
    var completedAt: Date
}

/// One pillar's share of a sealed jar, frozen when it sealed: how many charms, and the color they were.
nonisolated struct SealedBead: Codable, Equatable {
    let pillar: Pillar
    let count: Int
    /// The pillar's color at sealing, as sRGB hex ("#RRGGBB"); nil (a jar sealed before colors were kept) uses the
    /// pillar's color.
    let color: String?
}

/// A sealed month: an immutable snapshot of that month's jar, standing labelled on the shelf. Everything the shelf
/// and the inspector show comes from here (never from the live goals), so editing, unchecking or deleting goals
/// afterwards leaves it exactly as it was sealed.
nonisolated struct ArchivedMonth: Codable, Identifiable, Equatable {
    /// yyyy-MM, e.g. "2026-12".
    let id: String
    /// Short shelf label, e.g. "DEC".
    let label: String
    /// e.g. "December 2026".
    let fullTitle: String
    /// What was completed, in order (the inspector's list).
    private(set) var entries: [CompletedLogEntry]
    /// Charms per pillar, in `Pillar.allCases` order, with their colors.
    private(set) var beads: [SealedBead]
    /// Tasks done in the month.
    private(set) var total: Int
    /// The jar and cork it was sealed in (a `ShopCategory.jar` item id).
    private(set) var jarStyle: String
    /// When it was sealed (nil for jars sealed before this was kept).
    private(set) var sealedAt: Date?
    /// The keepsakes as they lay in the jar, posed relative to the jar's middle. nil when they weren't kept (sealed
    /// before this existed, or more than one jar went into the month): the shelf then lays out a pile from `beads`.
    private(set) var charms: [SavedJarItem]?

    init(id: String, entries: [CompletedLogEntry], jarStyle: String = Self.defaultJarStyle, sealedAt: Date? = nil,
         charms: [SavedJarItem]? = nil) {
        self.id = id
        let names = Self.names(for: id)
        label = names.label
        fullTitle = names.fullTitle
        self.entries = entries
        beads = Self.beads(for: entries)
        total = entries.count
        self.jarStyle = jarStyle
        self.sealedAt = sealedAt
        self.charms = charms
    }

    /// Sealing more into the same month (the dev shortcut's mid-month seal, then the real one): the snapshot is
    /// taken again over everything, in the newer jar style. Nothing already sealed is lost.
    mutating func seal(more: [CompletedLogEntry], jarStyle: String, at date: Date) {
        entries += more
        beads = Self.beads(for: entries)
        total = entries.count
        self.jarStyle = jarStyle
        sealedAt = date
        charms = nil  // two piles can't share one jar
    }

    static let defaultJarStyle = "jar.clear"

    var pillarCounts: [Pillar: Int] {
        beads.reduce(into: [:]) { $0[$1.pillar, default: 0] += $1.count }
    }

    private static func beads(for entries: [CompletedLogEntry]) -> [SealedBead] {
        let counts = entries.reduce(into: [Pillar: Int]()) { $0[$1.pillar, default: 0] += 1 }
        return Pillar.allCases.compactMap { pillar in
            guard let count = counts[pillar], count > 0 else { return nil }
            return SealedBead(pillar: pillar, count: count, color: hex(pillar.nsColor))
        }
    }

    private static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, fullTitle, entries, beads, total, jarStyle, sealedAt, charms
    }

    /// Jars sealed before snapshots were kept have only their entries (which nothing has changed since they
    /// sealed, apart from takebacks that no longer happen): their snapshot is taken from those, once, on load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        let names = Self.names(for: id)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? names.label
        fullTitle = try c.decodeIfPresent(String.self, forKey: .fullTitle) ?? names.fullTitle
        entries = try c.decodeIfPresent([CompletedLogEntry].self, forKey: .entries) ?? []
        beads = try c.decodeIfPresent([SealedBead].self, forKey: .beads) ?? Self.beads(for: entries)
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? entries.count
        jarStyle = try c.decodeIfPresent(String.self, forKey: .jarStyle) ?? Self.defaultJarStyle
        sealedAt = try c.decodeIfPresent(Date.self, forKey: .sealedAt)
        charms = try c.decodeIfPresent([SavedJarItem].self, forKey: .charms)
    }

    /// "DEC" and "December 2026" for "2026-12", in the user's language.
    static func names(for monthID: String) -> (label: String, fullTitle: String) {
        let parts = monthID.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return (monthID, monthID) }
        let formatter = DateFormatter()
        let short = formatter.shortStandaloneMonthSymbols[parts[1] - 1].replacingOccurrences(of: ".", with: "")
        let full = formatter.standaloneMonthSymbols[parts[1] - 1]
        return (String(short.prefix(3)).uppercased(), "\(full.capitalized) \(parts[0])")
    }
}

/// One item in the jar, where it rested when saved.
nonisolated struct SavedJarItem: Codable, Equatable {
    let id: UUID
    /// `JarItem` raw value, kept as a string so a renamed or removed model can't break loading.
    let item: String
    /// Column-major 4×4 world transform.
    let transform: [Float]

    init(id: UUID, item: String, worldTransform m: simd_float4x4) {
        self.id = id
        self.item = item
        transform = [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
    }

    var worldTransform: simd_float4x4? {
        guard transform.count == 16, transform.allSatisfy(\.isFinite) else { return nil }
        let c = stride(from: 0, to: 16, by: 4).map { SIMD4(transform[$0], transform[$0 + 1], transform[$0 + 2], transform[$0 + 3]) }
        return simd_float4x4(columns: (c[0], c[1], c[2], c[3]))
    }
}

/// A keepsake slot taken on some day: the goal whose completion dropped it, the item, and the completion's log entry.
nonisolated struct KeepsakeClaim: Codable, Equatable {
    let goalID: UUID
    let itemID: UUID
    let entryID: UUID?
}

/// One day's keepsakes and coin payouts: every completion drops a keepsake until the jar is full; after that each is
/// overflow and earns a coin, at most `GoalStore.overflowCoinsPerDay` a day and never twice for the same goal.
nonisolated struct DailyPayout: Codable, Equatable {
    /// Today's dropped keepsakes in the order they fell (so an uncheck or delete takes out the right one).
    var keepsakes: [KeepsakeClaim] = []
    /// Goals that already earned today's overflow coin (so uncheck + re-check can't farm).
    var paidCoinGoalIDs: [UUID] = []

    var keepsakeGoalIDs: [UUID] { keepsakes.map(\.goalID) }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case keepsakes, paidCoinGoalIDs
        // Version 5 kept one keepsake a day.
        case keepsakeGoalID, keepsakeItemID, keepsakeEntryID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paidCoinGoalIDs = try c.decodeIfPresent([UUID].self, forKey: .paidCoinGoalIDs) ?? []
        if let claims = try c.decodeIfPresent([KeepsakeClaim].self, forKey: .keepsakes) {
            keepsakes = claims
        } else if let goalID = try c.decodeIfPresent(UUID.self, forKey: .keepsakeGoalID),
                  let itemID = try c.decodeIfPresent(UUID.self, forKey: .keepsakeItemID) {
            keepsakes = [KeepsakeClaim(goalID: goalID, itemID: itemID,
                                       entryID: try c.decodeIfPresent(UUID.self, forKey: .keepsakeEntryID))]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(keepsakes, forKey: .keepsakes)
        try c.encode(paidCoinGoalIDs, forKey: .paidCoinGoalIDs)
    }
}

/// Everything Grain keeps between launches.
nonisolated struct GrainState: Codable {
    var version = 8
    var daily: [DailyGoal] = []
    var weekly: [WeeklyGoal] = []
    var jarItems: [SavedJarItem] = []
    /// Local calendar day (yyyy-MM-dd) the Today list was last fresh for.
    var lastActiveDate: String?
    /// ISO week (e.g. 2026-W52) the weekly counts belong to.
    var weekID: String?
    /// The month (yyyy-MM) the active jar is collecting.
    var activeMonthID: String?
    var activeMonthEntries: [CompletedLogEntry] = []
    /// Sealed months, oldest first.
    var archivedMonths: [ArchivedMonth] = []
    var coins = 0
    /// Payout records by local day (yyyy-MM-dd), kept for the last week or so.
    var dailyPayouts: [String: DailyPayout] = [:]
    /// Months (yyyy-MM) whose seal bonus has been paid.
    var sealedMonthsPaid: [String] = []
    /// Weekly goals whose quest bonus has been paid, as "<weekID>|<goal id>" (current week only).
    var paidWeeklyQuests: [String] = []
    /// Shop items bought (the free defaults are always owned and needn't be listed).
    var unlockedShopItemIDs: [String] = []
    /// The item in use on each shop shelf; a missing category uses its free default.
    var equippedShopItems: [ShopCategory: String] = [:]
    /// The month (yyyy-MM) whose weekly goals were last kept or edited at its start (nil: never asked yet).
    var goalsReviewedMonthID: String?
    /// Every finished week of every weekly goal, oldest first (for the month's brief).
    var weekLog: [WeekRecord] = []

    init(daily: [DailyGoal] = [], weekly: [WeeklyGoal] = [], jarItems: [SavedJarItem] = [],
         lastActiveDate: String? = nil, weekID: String? = nil, activeMonthID: String? = nil,
         activeMonthEntries: [CompletedLogEntry] = [], archivedMonths: [ArchivedMonth] = [],
         coins: Int = 0, dailyPayouts: [String: DailyPayout] = [:], sealedMonthsPaid: [String] = [],
         paidWeeklyQuests: [String] = [], unlockedShopItemIDs: [String] = [],
         equippedShopItems: [ShopCategory: String] = [:], goalsReviewedMonthID: String? = nil,
         weekLog: [WeekRecord] = []) {
        self.daily = daily
        self.weekly = weekly
        self.jarItems = jarItems
        self.lastActiveDate = lastActiveDate
        self.weekID = weekID
        self.activeMonthID = activeMonthID
        self.activeMonthEntries = activeMonthEntries
        self.archivedMonths = archivedMonths
        self.coins = coins
        self.dailyPayouts = dailyPayouts
        self.sealedMonthsPaid = sealedMonthsPaid
        self.paidWeeklyQuests = paidWeeklyQuests
        self.unlockedShopItemIDs = unlockedShopItemIDs
        self.equippedShopItems = equippedShopItems
        self.goalsReviewedMonthID = goalsReviewedMonthID
        self.weekLog = weekLog
    }

    private enum CodingKeys: String, CodingKey {
        case version, daily, weekly, jarItems, lastActiveDate, weekID, activeMonthID, activeMonthEntries, archivedMonths
        case coins, dailyPayouts, sealedMonthsPaid, paidWeeklyQuests
        case unlockedShopItemIDs, equippedShopItems, goalsReviewedMonthID, weekLog
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        daily = try c.decodeIfPresent([DailyGoal].self, forKey: .daily) ?? []
        weekly = try c.decodeIfPresent([WeeklyGoal].self, forKey: .weekly) ?? []
        jarItems = try c.decodeIfPresent([SavedJarItem].self, forKey: .jarItems) ?? []
        lastActiveDate = try c.decodeIfPresent(String.self, forKey: .lastActiveDate)
        weekID = try c.decodeIfPresent(String.self, forKey: .weekID)
        activeMonthID = try c.decodeIfPresent(String.self, forKey: .activeMonthID)
        activeMonthEntries = try c.decodeIfPresent([CompletedLogEntry].self, forKey: .activeMonthEntries) ?? []
        archivedMonths = try c.decodeIfPresent([ArchivedMonth].self, forKey: .archivedMonths) ?? []
        coins = try c.decodeIfPresent(Int.self, forKey: .coins) ?? 0
        dailyPayouts = try c.decodeIfPresent([String: DailyPayout].self, forKey: .dailyPayouts) ?? [:]
        sealedMonthsPaid = try c.decodeIfPresent([String].self, forKey: .sealedMonthsPaid) ?? []
        paidWeeklyQuests = try c.decodeIfPresent([String].self, forKey: .paidWeeklyQuests) ?? []
        unlockedShopItemIDs = try c.decodeIfPresent([String].self, forKey: .unlockedShopItemIDs) ?? []
        // Read as plain strings so an unknown category (from a newer build) is skipped, not fatal.
        let equipped = try c.decodeIfPresent([String: String].self, forKey: .equippedShopItems) ?? [:]
        equippedShopItems = Dictionary(uniqueKeysWithValues: equipped.compactMap { key, value in
            ShopCategory(rawValue: key).map { ($0, value) }
        })
        goalsReviewedMonthID = try c.decodeIfPresent(String.self, forKey: .goalsReviewedMonthID)
        weekLog = try c.decodeIfPresent([WeekRecord].self, forKey: .weekLog) ?? []
        migrateRepeatingDailyGoals(try c.decodeIfPresent([LegacySchedule].self, forKey: .daily) ?? [])
    }

    /// Version 2 put repeat schedules on Today goals. Those now live on weekly goals, so each repeating Today goal
    /// becomes a scheduled weekly goal (target = its days per week), keeping today's check and dropped item.
    private mutating func migrateRepeatingDailyGoals(_ legacy: [LegacySchedule]) {
        for record in legacy {
            guard let days = record.schedule?.weekdays, !days.isEmpty,
                  let index = daily.firstIndex(where: { $0.id == record.id }) else { continue }
            let old = daily.remove(at: index)
            var goal = WeeklyGoal(title: old.title, pillar: old.pillar, targetCount: days.count, scheduledDays: days)
            goal.id = old.id
            if old.isCompleted, let day = lastActiveDate {
                goal.completedCount = 1
                goal.todayCheck = TodayCheck(day: day, spawnedItemID: old.spawnedItemID, countedWeeklyIDs: [old.id] + old.countedWeeklyIDs)
            }
            weekly.append(goal)
        }
    }

    /// Just the version-2 schedule of a Today goal: {"kind": "once" | "daily" | "weekdays", "days": [..]}.
    private struct LegacySchedule: Decodable {
        struct Schedule: Decodable {
            let kind: String
            let days: [Int]?

            /// Weekdays it repeated on; empty for a one-off.
            var weekdays: Set<Int> {
                switch kind {
                case "daily": Weekdays.all
                case "weekdays": Set(days ?? []).intersection(Weekdays.all)
                default: []
                }
            }
        }
        let id: UUID
        let schedule: Schedule?
    }
}

/// Day and week keys for a moment in the user's local calendar.
nonisolated struct CalendarDay: Equatable {
    /// yyyy-MM-dd
    let key: String
    /// ISO-8601 week, e.g. 2026-W52 (weeks start on Monday).
    let weekID: String
    /// 1 = Sunday … 7 = Saturday.
    let weekday: Int
    /// yyyy-MM
    var monthID: String { String(key.prefix(7)) }

    init(_ date: Date, timeZone: TimeZone = .current) {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        let d = gregorian.dateComponents([.year, .month, .day, .weekday], from: date)
        key = String(format: "%04d-%02d-%02d", d.year ?? 0, d.month ?? 0, d.day ?? 0)
        weekday = d.weekday ?? 1
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = timeZone
        let w = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        weekID = String(format: "%04d-W%02d", w.yearForWeekOfYear ?? 0, w.weekOfYear ?? 0)
    }
}

/// A goal that was just deleted, with everything needed to put it back exactly (completion, jar-item links, position).
enum DeletedGoal: Equatable {
    case daily(DailyGoal, index: Int)
    case weekly(WeeklyGoal, index: Int)

    var title: String {
        switch self {
        case .daily(let goal, _): goal.title
        case .weekly(let goal, _): goal.title
        }
    }
}

/// Owns the goals and the jar, keeps them in step (checking a goal drops its pillar's keepsake, unchecking
/// pops it back out), and saves everything to `Application Support/Grain/state.json` on every change.
@Observable
final class GoalStore {
    let jar: JarSceneController
    /// One-off Today tasks and wins.
    private(set) var daily: [DailyGoal]
    private(set) var weekly: [WeeklyGoal]
    /// The day the lists are current for; rolls forward in `rolloverIfNeeded()`.
    private(set) var today: CalendarDay
    /// True while a sidebar text field has focus, so the debug bar's bare-key shortcuts don't fire while typing.
    var isEditingText = false
    /// The month the active jar is collecting (yyyy-MM), and what's been completed in it so far.
    private(set) var activeMonthID: String
    private(set) var activeMonthEntries: [CompletedLogEntry]
    /// Sealed months, oldest first; each stands on the shelf as a jar.
    private(set) var archivedMonths: [ArchivedMonth] {
        didSet { jar.showArchivedMonths(archivedMonths) }
    }
    /// Coins: +1 per overflow completion with the jar full (up to `overflowCoinsPerDay` a day), +`questBonus` when a
    /// weekly goal reaches its target, +`sealBonus` per sealed month.
    private(set) var coins: Int
    /// The latest award, for the sidebar's brief "+1" (a new id each time).
    private(set) var coinEvent: CoinEvent?
    /// Called for every completion while the jar is full, with the keepsake that would have dropped and the coin it
    /// earned (nil once today's overflow coins are used up), so the scene can poof it (into a coin).
    @ObservationIgnored var onOverflow: ((Overflow) -> Void)?
    /// Bumps on every completion, whatever it dropped or earned, so the "tasks done" counter can pulse.
    private(set) var completionPulse = 0
    @ObservationIgnored private var dailyPayouts: [String: DailyPayout]
    @ObservationIgnored private var sealedMonthsPaid: [String]
    @ObservationIgnored private var paidWeeklyQuests: [String]
    /// Shop items bought; the free defaults are always owned on top of these.
    private(set) var unlockedShopItemIDs: Set<String>
    /// The item in use on each shop shelf (always filled; see `equippedItem(in:)`).
    private(set) var equippedShopItems: [ShopCategory: String]
    /// The month whose weekly goals were kept or edited at its start; see `needsGoalReview`.
    private(set) var goalsReviewedMonthID: String
    /// How every weekly goal stood at the end of each finished week, oldest first.
    private(set) var weekLog: [WeekRecord]
    /// Keepsakes the last delete took out of the jar, so undoing it can drop them again.
    @ObservationIgnored private var lastDeletedKeepsakes: [ReleasedKeepsake] = []
    static let overflowCoinsPerDay = 3
    static let questBonus = 5
    static let sealBonus = 5
    /// Days of payout records kept (a week, so undoing a session from earlier in the week still finds its keepsake).
    static let payoutHistoryDays = 8

    struct CoinEvent: Equatable, Identifiable {
        let id = UUID()
        let amount: Int
        let source: CoinSource
    }

    enum CoinSource: Equatable {
        /// A completion with the jar full: `item` is the keepsake it would have dropped.
        case overflow(item: JarItem)
        case weeklyQuest(goalID: UUID)
        case seal(monthID: String)
        /// The one-time welcome gift at the end of onboarding.
        case starterGift
    }

    /// A completion that found the jar full: the keepsake that would have dropped, and its coin if it earned one.
    struct Overflow: Equatable {
        let item: JarItem
        let coin: CoinEvent?
    }

    /// Where a released keepsake was attached on its goal, so undo can attach a new drop in the same place.
    private enum ReleasedKeepsake {
        case daily(entryID: UUID?)
        case todayCheck(entryID: UUID?)
        case session(entryID: UUID?)
    }

    /// The last deleted goal, restorable with `undoLastDelete()` for `undoWindow` after the delete.
    private(set) var lastDeleted: DeletedGoal?
    /// The window's undo manager (set by the sidebar), so ⌘Z / Edit › Undo can restore a deleted goal.
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?
    static let undoWindow: Duration = .seconds(5)

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let onboardingDefaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(subsystem: "Grain", category: "GoalStore")

    /// `fileURL: nil` keeps everything in memory (previews and tests); `now` is injectable for tests.
    /// `onboardingDefaults` stores whether the first-launch flow was completed: by default the standard defaults
    /// for a saved store, and none for an in-memory one (which then never shows it); tests may pass their own.
    init(jar: JarSceneController = JarSceneController(), fileURL: URL? = GoalStore.defaultFileURL,
         now: @escaping () -> Date = Date.init, onboardingDefaults: UserDefaults? = nil) {
        self.jar = jar
        self.fileURL = fileURL
        self.now = now
        let state = Self.load(from: fileURL, logger: logger)
        let defaults = onboardingDefaults ?? (fileURL == nil ? nil : .standard)
        self.onboardingDefaults = defaults
        // Anyone who already has goals or history is a returning user: straight to their desk, never the flow.
        let isReturning = !state.daily.isEmpty || !state.weekly.isEmpty || !state.archivedMonths.isEmpty
            || !state.activeMonthEntries.isEmpty || state.coins > 0
        if let defaults {
            // A requested replay (Debug › Reset Onboarding) wins over the returning-user rule until it's finished.
            let replaying = defaults.bool(forKey: Self.onboardingReplayKey)
            if isReturning, !replaying, !defaults.bool(forKey: Self.onboardingKey) { defaults.set(true, forKey: Self.onboardingKey) }
            hasCompletedOnboarding = defaults.bool(forKey: Self.onboardingKey)
            hasSeenMonthGuide = defaults.bool(forKey: Self.monthGuideKey)
        } else {
            hasCompletedOnboarding = true
            hasSeenMonthGuide = true
        }
        let current = CalendarDay(now())
        daily = state.daily
        weekly = state.weekly
        today = current
        activeMonthID = state.activeMonthID ?? current.monthID
        activeMonthEntries = state.activeMonthEntries
        archivedMonths = state.archivedMonths
        coins = max(0, state.coins)
        dailyPayouts = state.dailyPayouts
        sealedMonthsPaid = state.sealedMonthsPaid
        paidWeeklyQuests = state.paidWeeklyQuests
        unlockedShopItemIDs = Set(state.unlockedShopItemIDs.filter { ShopCatalog.item($0) != nil })
        equippedShopItems = Self.validEquipment(state.equippedShopItems, unlocked: Set(state.unlockedShopItemIDs))
        // Never asked before (a new user, or a save from before the prompt): nothing to review until next month.
        goalsReviewedMonthID = state.goalsReviewedMonthID ?? (state.activeMonthID ?? current.monthID)
        weekLog = state.weekLog
        jar.showArchivedMonths(state.archivedMonths)
        jar.restoreSavedItems(state.jarItems)
        jar.onContentsChanged = { [weak self] in self?.save() }
        // A state file from before rollover existed has no dates: treat it as today's, so nothing resets on upgrade.
        rollover(fromDay: state.lastActiveDate ?? current.key, week: state.weekID ?? current.weekID, to: current)

        // Roll over at midnight while running, and on waking up or returning to the app (covers missed notifications).
        let center = NotificationCenter.default
        for name in [Notification.Name.NSCalendarDayChanged, NSApplication.didBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rolloverIfNeeded() }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rolloverIfNeeded() }
            })
    }

    // MARK: - Onboarding

    static let onboardingKey = "hasCompletedOnboarding"
    static let onboardingReplayKey = "onboardingReplayRequested"
    static let starterCoinsKey = "hasClaimedStarterCoins"
    static let monthGuideKey = "hasSeenMonthGuide"
    /// The welcome gift: enough for any one item in the shop.
    static let starterCoins = 15

    /// False only for a brand-new user (no goals, no history) until the first-launch flow is finished or skipped.
    private(set) var hasCompletedOnboarding: Bool
    /// The one-time guide to adjusting goals, shown the first time a new month can be reviewed.
    private(set) var hasSeenMonthGuide: Bool

    /// One goal chosen in the first-launch flow.
    struct StarterGoal: Identifiable, Equatable {
        var id = UUID()
        var title: String
        var pillar: Pillar
        var target: Int
        var isSelected = true
        /// Days it appears in Today (from "Break down a goal"); empty means any day.
        var days: Set<Int> = []
        /// A one-off task to add to Today with it (from "Break down a goal").
        var firstStep: String?
    }

    /// Recurring weekly starters, one small concrete goal per pillar, each "any day" (it shows in Today until the
    /// week's target is met, and resets every week like every weekly goal).
    static let starterTemplates: [StarterGoal] = [
        StarterGoal(title: "Run 20 min", pillar: .fitness, target: 3),
        StarterGoal(title: "Review 1 math unit", pillar: .academic, target: 4),
        StarterGoal(title: "Ship 1 feature", pillar: .projects, target: 2),
        StarterGoal(title: "Practice 15 mins of piano", pillar: .creative, target: 3),
    ]

    /// Adds the chosen starters (selected, with a title) as recurring weekly goals, in order.
    func addStarterGoals(_ goals: [StarterGoal]) {
        for goal in goals where goal.isSelected {
            add(ShapedGoal(title: goal.title, pillar: goal.pillar, target: goal.target, days: goal.days,
                           firstStep: goal.firstStep))
        }
    }

    /// Whether the welcome gift was already given (kept in defaults, so replaying onboarding can't farm coins).
    var hasClaimedStarterCoins: Bool { onboardingDefaults?.bool(forKey: Self.starterCoinsKey) ?? true }

    /// Gives the welcome coins once per install; false if they were already claimed (or the store has no defaults).
    @discardableResult
    func claimStarterCoins() -> Bool {
        guard let onboardingDefaults, !onboardingDefaults.bool(forKey: Self.starterCoinsKey) else { return false }
        onboardingDefaults.set(true, forKey: Self.starterCoinsKey)
        award(Self.starterCoins, from: .starterGift)
        save()
        return true
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        onboardingDefaults?.set(true, forKey: Self.onboardingKey)
        onboardingDefaults?.removeObject(forKey: Self.onboardingReplayKey)
    }

    /// Debug: shows the first-launch flow again (goals and jar are left as they are), also after a relaunch until
    /// it's finished or skipped.
    func resetOnboarding() {
        hasCompletedOnboarding = false
        hasSeenMonthGuide = false
        onboardingDefaults?.set(false, forKey: Self.onboardingKey)
        onboardingDefaults?.set(false, forKey: Self.monthGuideKey)
        onboardingDefaults?.set(true, forKey: Self.onboardingReplayKey)
    }

    /// Weekly goals surfaced in Today as checkable rows (shown above the one-off tasks), see `isInToday(_:)`.
    var weeklyInToday: [WeeklyGoal] {
        weekly.filter(isInToday)
    }

    /// Any-day goals follow you every day, scheduled goals appear on their picked days, and either kind steps
    /// aside once the week's target is met. A goal checked off today stays, so a misclick can still be unchecked.
    func isInToday(_ goal: WeeklyGoal) -> Bool {
        let dueToday = goal.scheduledDays.isEmpty || goal.isScheduled(on: today.weekday)
        return dueToday && (goal.completedCount < goal.targetCount || isCheckedToday(goal))
    }

    /// Days left in the Monday–Sunday week, today included: Monday 7 … Saturday 2, Sunday 1.
    var daysLeftInWeek: Int { today.weekday == 1 ? 1 : 9 - today.weekday }

    /// A quiet warning once the week's remaining days only just cover (or no longer cover) the sessions still to go,
    /// e.g. "2 left · 2 days left" or "1 left · Last day". Nil while there's room.
    func runwayNudge(for goal: WeeklyGoal) -> String? {
        if goal.createdWeekID == today.weekID { return nil }  // its first week: a late start isn't falling behind
        let sessionsLeft = max(0, goal.targetCount - goal.completedCount)
        let days = daysLeftInWeek
        guard sessionsLeft > 0, days <= sessionsLeft else { return nil }
        return days == 1 ? "\(sessionsLeft) left · Last day" : "\(sessionsLeft) left · \(days) days left"
    }

    func isCheckedToday(_ goal: WeeklyGoal) -> Bool { goal.isChecked(on: today.key) }

    static var defaultFileURL: URL? {
        // Inside the app sandbox this resolves to the app's container.
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "Grain", directoryHint: .isDirectory)
            .appending(path: "state.json", directoryHint: .notDirectory)
    }

    // MARK: - Rollover

    /// Starts a fresh day (and, at a week boundary, a fresh week) if the calendar has moved on. Cheap; safe to call often.
    func rolloverIfNeeded() {
        let current = CalendarDay(now())
        guard current != today else { return }
        rollover(fromDay: today.key, week: today.weekID, to: current)
    }

    /// New day: completed one-off tasks are cleared (unfinished ones carry over) and scheduled weekly goals are
    /// unchecked, ready to surface again on their days. New week: weekly counts start again.
    /// Items already in the jar always stay.
    private func rollover(fromDay previousDay: String, week previousWeek: String, to current: CalendarDay) {
        today = current
        var changed = false
        if previousDay != current.key {
            daily.removeAll(where: \.isCompleted)
            for index in weekly.indices { weekly[index].todayCheck = nil }
            let kept = Set(dailyPayouts.keys.sorted().suffix(Self.payoutHistoryDays))
            dailyPayouts = dailyPayouts.filter { kept.contains($0.key) }
            changed = true
        }
        if previousWeek != current.weekID {
            if previousWeek < current.weekID { recordWeek(previousWeek, endingIn: CalendarDay.weekEndMonthID(forDay: previousDay)) }
            for index in weekly.indices {
                weekly[index].completedCount = 0
                weekly[index].manualCount = 0
                weekly[index].spawnedItemIDs = []
            }
            paidWeeklyQuests.removeAll { !$0.hasPrefix(current.weekID + "|") }
            changed = true
        }
        // An empty month has nothing to seal: just start collecting the new one.
        if activeMonthID != current.monthID, activeMonthEntries.isEmpty {
            activeMonthID = current.monthID
            changed = true
        }
        guard changed else { return }
        expireUndo()  // a goal deleted yesterday would come back stale
        logger.info("Rolled over from \(previousDay, privacy: .public) to \(current.key, privacy: .public)")
        save()
    }

    /// Keeps how each weekly goal did in the week that just ended. A goal's first week isn't held against it, and
    /// weeks Grain was never opened in leave no record.
    private func recordWeek(_ week: String, endingIn month: String) {
        for goal in weekly where goal.createdWeekID != week {
            guard !weekLog.contains(where: { $0.goalID == goal.id && $0.weekID == week }) else { continue }
            weekLog.append(WeekRecord(goalID: goal.id, title: goal.title, pillar: goal.pillar, weekID: week, monthID: month,
                                      target: goal.targetCount, done: goal.completedCount))
        }
    }

    // MARK: - Month log

    /// True when the calendar has moved past the active jar's month and that month has entries to put on the shelf.
    var needsMonthSeal: Bool {
        activeMonthID != CalendarDay(now()).monthID && !activeMonthEntries.isEmpty
    }

    /// Moves the active month's entries onto the shelf once the calendar has moved past it (no-op otherwise).
    /// The 3D items in the active jar are left as they are; the seal ritual clears them itself.
    func sealActiveMonth() {
        guard needsMonthSeal else { return }
        commitSeal()
    }

    /// Files the active month on the shelf now and starts collecting the current calendar month. Used by the seal
    /// ritual at month end, and by its dev shortcut mid-month: then the entries go under the current month's id,
    /// merged into any earlier seal of that same month, so nothing already archived is lost or duplicated.
    @discardableResult
    func commitSeal() -> ArchivedMonth {
        let id = activeMonthID
        // The jar is frozen as it is now, in the jar and cork it's wearing.
        let style = equippedItem(in: .jar).id
        if let index = archivedMonths.firstIndex(where: { $0.id == id }) {
            archivedMonths[index].seal(more: activeMonthEntries, jarStyle: style, at: now())
        } else {
            archivedMonths.append(ArchivedMonth(id: id, entries: activeMonthEntries, jarStyle: style, sealedAt: now(),
                                                charms: jar.charmsForSealing()))
            archivedMonths.sort { $0.id < $1.id }
        }
        let sealed = archivedMonths.first { $0.id == id }!
        activeMonthEntries = []
        activeMonthID = CalendarDay(now()).monthID
        if !sealedMonthsPaid.contains(id) {
            sealedMonthsPaid.append(id)
            award(Self.sealBonus, from: .seal(monthID: id))
        }
        logger.info("Sealed \(id, privacy: .public): \(sealed.entries.count) entries")
        save()
        return sealed
    }

    /// Month name for the seal button and ritual ("November").
    var activeMonthName: String {
        ArchivedMonth.names(for: activeMonthID).fullTitle.split(separator: " ").first.map(String.init) ?? activeMonthID
    }

    /// Which shelf slot the active month's jar will stand on once sealed (its existing slot when re-sealing a month,
    /// otherwise the next free one; with a full shelf the older jars shift left and it takes the last slot).
    func sealSlotIndex(slotCount: Int) -> Int {
        guard slotCount > 0 else { return 0 }
        let ids = archivedMonths.map(\.id)
        let shown = Array(ids.suffix(slotCount))
        if let existing = shown.firstIndex(of: activeMonthID) { return existing }
        var after = ids.filter { $0 != activeMonthID } + [activeMonthID]
        after.sort()
        after = Array(after.suffix(slotCount))
        return after.firstIndex(of: activeMonthID) ?? slotCount - 1
    }

    /// Logs a completion for the month and returns its id (kept on the goal, so an uncheck or − can remove it).
    /// If the previous month is still waiting to be sealed, it's sealed first so months never mix: its charms go
    /// to the shelf with it, and this completion drops into a fresh, empty jar.
    private func recordCompletion(title: String, pillar: Pillar) -> UUID {
        if needsMonthSeal {
            sealActiveMonth()
            jar.clear()
        }
        let current = CalendarDay(now()).monthID
        if activeMonthID != current { activeMonthID = current }  // empty month: nothing to keep
        let entry = CompletedLogEntry(title: title, pillar: pillar, completedAt: now())
        activeMonthEntries.append(entry)
        return entry.id
    }

    /// Takes a completion back out of the active month. One already sealed stays in its jar: a sealed month is
    /// history, and unchecking, − or deleting a goal afterwards only changes this week's count.
    private func removeCompletion(_ id: UUID?) {
        guard let id, let index = activeMonthEntries.firstIndex(where: { $0.id == id }) else { return }
        activeMonthEntries.remove(at: index)
    }

    // MARK: - New month

    /// A new month has begun (the last one sealed, or it was empty) and the weekly goals haven't been looked at
    /// for it yet: the desk offers to keep or edit them, or to break down a new one (with no weekly goals, only
    /// that). Never blocks anything, and never touches the shelf.
    var needsGoalReview: Bool {
        hasCompletedOnboarding && !needsMonthSeal && goalsReviewedMonthID != activeMonthID
    }

    /// The first review there's something to adjust in: it comes with a short guide.
    var needsMonthGuide: Bool { needsGoalReview && !hasSeenMonthGuide && !weekly.isEmpty }

    func completeMonthGuide() {
        guard !hasSeenMonthGuide else { return }
        hasSeenMonthGuide = true
        onboardingDefaults?.set(true, forKey: Self.monthGuideKey)
    }

    /// The weekly goals were kept as they are, or opened to edit, for the active month.
    func markGoalsReviewed() {
        guard goalsReviewedMonthID != activeMonthID else { return }
        goalsReviewedMonthID = activeMonthID
        save()
    }

    /// Each weekly goal with its finished weeks since the last review, the most missed first.
    var goalReviews: [GoalReview] {
        let period = weekLog.filter { $0.monthID >= goalsReviewedMonthID && $0.monthID < activeMonthID }
        let reviews = weekly.map { goal in
            let records = period.filter { $0.goalID == goal.id }
            return GoalReview(goal: goal, records: records,
                              isReplaced: !records.isEmpty && goal.createdWeekID == today.weekID)
        }
        // By misses, otherwise in the Week tab's order.
        return reviews.enumerated().sorted {
            $0.element.missed != $1.element.missed ? $0.element.missed > $1.element.missed : $0.offset < $1.offset
        }.map(\.element)
    }

    /// "How December went", or since when, if more than one month went by.
    var reviewTitle: String {
        func name(_ id: String) -> String {
            ArchivedMonth.names(for: id).fullTitle.split(separator: " ").first.map(String.init) ?? id
        }
        let previous = CalendarDay.monthID(before: activeMonthID)
        return goalsReviewedMonthID < previous ? "How it went since \(name(goalsReviewedMonthID))" : "How \(name(previous)) went"
    }

    /// Finishes the month's review with the targets chosen in it. Unlike `setTarget`, a smaller target that isn't
    /// met yet can still earn this week's bonus: cutting down is what the brief advises.
    func applyReview(targets: [WeeklyGoal.ID: Int]) {
        rolloverIfNeeded()
        for index in weekly.indices {
            guard let target = targets[weekly[index].id]?.clamped(to: Self.targetRange),
                  weekly[index].targetCount != target else { continue }
            weekly[index].targetCount = target
            spendQuestBonusIfMet(weekly[index])
        }
        goalsReviewedMonthID = activeMonthID
        save()
    }

    /// Turns a goal into a smaller one in place: this week's count and every charm it dropped stay. It counts as new
    /// this week, so a late start isn't held against it.
    func replaceWeekly(_ id: WeeklyGoal.ID, with shaped: ShapedGoal) {
        rolloverIfNeeded()
        let title = shaped.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = weekly.firstIndex(where: { $0.id == id }) else { return }
        weekly[index].title = title
        weekly[index].pillar = shaped.pillar
        weekly[index].targetCount = shaped.target.clamped(to: Self.targetRange)
        weekly[index].scheduledDays = shaped.days.intersection(Weekdays.all)
        weekly[index].createdWeekID = today.weekID
        spendQuestBonusIfMet(weekly[index])
        if let firstStep = shaped.firstStep { addDaily(title: firstStep, pillar: shaped.pillar) }
        save()
    }

    /// An edit that leaves the goal already at its target must not earn the week's bonus with the next session.
    private func spendQuestBonusIfMet(_ goal: WeeklyGoal) {
        let key = "\(today.weekID)|\(goal.id.uuidString)"
        if goal.completedCount >= goal.targetCount, !paidWeeklyQuests.contains(key) { paidWeeklyQuests.append(key) }
    }

    /// Tasks done per pillar: the active jar's, and those plus every sealed month's.
    var pillarTotals: PillarTotals {
        let month = activeMonthEntries.reduce(into: [Pillar: Int]()) { $0[$1.pillar, default: 0] += 1 }
        let allTime = archivedMonths.reduce(into: month) { $0.merge($1.pillarCounts, uniquingKeysWith: +) }
        return PillarTotals(month: month, allTime: allTime)
    }

    #if DEBUG
    /// Debug: gives the current weekly goals four made-up weeks last month and asks for the review again.
    func previewMonthBrief() {
        let month = CalendarDay.monthID(before: activeMonthID)
        weekLog.removeAll { $0.weekID.hasPrefix("preview") }
        for (index, goal) in weekly.enumerated() {
            weekly[index].createdWeekID = nil  // as if it had been around for those weeks
            for week in 0..<4 {
                let missed = index % 3 == 0 ? (week == 0 ? 1 : 2) : index % 3 == 1 ? 0 : (week == 3 ? 1 : 0)
                weekLog.append(WeekRecord(goalID: goal.id, title: goal.title, pillar: goal.pillar, weekID: "preview-\(week)",
                                          monthID: month, target: goal.targetCount, done: max(0, goal.targetCount - missed)))
            }
        }
        goalsReviewedMonthID = month
        save()
    }

    /// Debug: the same, as if it were the first new month.
    func previewMonthGuide() {
        hasSeenMonthGuide = false
        previewMonthBrief()
    }
    #endif

    // MARK: - Keepsakes and coins

    /// A completion today. Every one gets the pop and bumps "tasks done". It drops the pillar's keepsake (returned)
    /// unless the jar is full; then it's overflow: no item, and +1 coin if this goal hasn't been paid today and the
    /// day's cap isn't reached. If the jar is only held (inspecting), nothing drops.
    private func payOut(goalID: UUID, pillar: Pillar, entryID: UUID) -> UUID? {
        SoundManager.shared.play(.pop, volume: 0.55, pitchVariation: 0.04)
        completionPulse += 1
        var record = dailyPayouts[today.key] ?? DailyPayout()
        defer { dailyPayouts[today.key] = record }
        if !jar.isFull {
            guard let itemID = jar.drop(pillar.item, playsSound: false) else { return nil }
            record.keepsakes.append(KeepsakeClaim(goalID: goalID, itemID: itemID, entryID: entryID))
            return itemID
        }
        var coin: CoinEvent?
        if !record.paidCoinGoalIDs.contains(goalID), record.paidCoinGoalIDs.count < Self.overflowCoinsPerDay {
            record.paidCoinGoalIDs.append(goalID)
            coin = award(1, from: .overflow(item: pillar.item))
        }
        onOverflow?(Overflow(item: pillar.item, coin: coin))
        return nil
    }

    /// The keepsake `itemID` left the jar with its goal. Coins already earned stay.
    private func releaseKeepsake(itemID: UUID?) {
        guard let itemID else { return }
        for (day, record) in dailyPayouts where record.keepsakes.contains(where: { $0.itemID == itemID }) {
            dailyPayouts[day]?.keepsakes.removeAll { $0.itemID == itemID }
        }
    }

    /// The keepsake dropped by the completion logged as `entryID`, if it dropped one.
    private func keepsakeItem(forEntry entryID: UUID?) -> UUID? {
        guard let entryID else { return nil }
        return dailyPayouts.values.lazy.flatMap(\.keepsakes).first { $0.entryID == entryID }?.itemID
    }

    /// Today's claim for `itemID`, if that item dropped today.
    private func todayClaim(for itemID: UUID?) -> KeepsakeClaim? {
        guard let itemID else { return nil }
        return dailyPayouts[today.key]?.keepsakes.first { $0.itemID == itemID }
    }

    /// Takes a deleted goal's keepsake out of the jar if it holds one of today's slots (earlier days' items stay).
    private func releaseIfTodays(_ itemID: UUID?) -> KeepsakeClaim? {
        guard let claim = todayClaim(for: itemID) else { return nil }
        jar.popOutItem(id: claim.itemID)
        releaseKeepsake(itemID: claim.itemID)
        return claim
    }

    /// Drops a keepsake again for a restored goal, if the jar has room.
    private func reclaimKeepsake(goalID: UUID, pillar: Pillar, entryID: UUID?) -> UUID? {
        var record = dailyPayouts[today.key] ?? DailyPayout()
        guard !jar.isFull, let itemID = jar.drop(pillar.item) else { return nil }
        record.keepsakes.append(KeepsakeClaim(goalID: goalID, itemID: itemID, entryID: entryID))
        dailyPayouts[today.key] = record
        return itemID
    }

    /// +`questBonus` for each of `raised` that just reached its weekly target, once per goal per week.
    private func payWeeklyQuests(raised: [UUID]) {
        for id in raised {
            guard let goal = weekly.first(where: { $0.id == id }), goal.completedCount >= goal.targetCount else { continue }
            let key = "\(today.weekID)|\(id.uuidString)"
            guard !paidWeeklyQuests.contains(key) else { continue }
            paidWeeklyQuests.append(key)
            award(Self.questBonus, from: .weeklyQuest(goalID: id))
        }
    }

    /// Overflow coins make their sound when they land in the counter (see `onOverflow`); the rest chime now.
    @discardableResult
    private func award(_ amount: Int, from source: CoinSource) -> CoinEvent {
        coins += amount
        let event = CoinEvent(amount: amount, source: source)
        coinEvent = event
        if case .overflow = source, onOverflow != nil { return event }
        SoundManager.shared.playCoin()
        return event
    }

    // MARK: - Shop

    enum PurchaseResult: Equatable {
        case purchased, alreadyOwned, insufficientFunds, unknownItem
    }

    func owns(_ id: String) -> Bool { ShopCatalog.defaultIDs.contains(id) || unlockedShopItemIDs.contains(id) }

    func isEquipped(_ id: String) -> Bool {
        guard let item = ShopCatalog.item(id) else { return false }
        return equippedItem(in: item.category).id == id
    }

    func equippedItem(in category: ShopCategory) -> ShopItem {
        equippedShopItems[category].flatMap(ShopCatalog.item) ?? ShopCatalog.defaultItem(for: category)
    }

    func canAfford(_ id: String) -> Bool { ShopCatalog.item(id).map { coins >= $0.price } ?? false }

    /// Buys an item: checks the balance, takes the coins, unlocks it, puts it to use and saves. Owned items, unknown
    /// ids and short balances change nothing.
    @discardableResult
    func purchaseItem(_ id: String) -> PurchaseResult {
        guard let item = ShopCatalog.item(id) else { return .unknownItem }
        guard !owns(id) else { return .alreadyOwned }
        guard coins >= item.price else { return .insufficientFunds }
        coins -= item.price
        unlockedShopItemIDs.insert(id)
        equippedShopItems[item.category] = id
        SoundManager.shared.playCoin()
        logger.info("Bought \(id, privacy: .public) for \(item.price) coins")
        save()
        return .purchased
    }

    /// Puts an owned item to use on its shelf. Returns false for items not owned (or unknown).
    @discardableResult
    func equipItem(_ id: String) -> Bool {
        guard let item = ShopCatalog.item(id), owns(id) else { return false }
        guard !isEquipped(id) else { return true }
        equippedShopItems[item.category] = id
        SoundManager.shared.play(.counterTick, volume: 0.45, pitchVariation: 0.02)
        save()
        return true
    }

    /// Every category gets an owned, known item; anything else falls back to the free default.
    private static func validEquipment(_ saved: [ShopCategory: String], unlocked: Set<String>) -> [ShopCategory: String] {
        var result: [ShopCategory: String] = [:]
        for category in ShopCategory.allCases {
            let fallback = ShopCatalog.defaultItem(for: category).id
            if let id = saved[category], let item = ShopCatalog.item(id), item.category == category,
               item.isFree || unlocked.contains(id) {
                result[category] = id
            } else {
                result[category] = fallback
            }
        }
        return result
    }

    // MARK: - Counting Today checks toward the week

    /// One Today check counts a session on the scheduled goal that was checked (if any) and on every flexible
    /// (unscheduled) weekly goal of the same pillar, wherever there's room. Other scheduled goals aren't touched:
    /// they're specific routines that only count their own check-offs. Returns the goals it raised, so the uncheck
    /// lowers exactly those.
    private func countSession(for pillar: Pillar, scheduledGoal: WeeklyGoal.ID? = nil) -> [UUID] {
        var counted: [UUID] = []
        for w in weekly.indices where weekly[w].completedCount < weekly[w].targetCount {
            let goal = weekly[w]
            guard goal.id == scheduledGoal || (goal.pillar == pillar && goal.scheduledDays.isEmpty) else { continue }
            weekly[w].completedCount += 1
            counted.append(goal.id)
        }
        return counted
    }

    private func uncountSession(_ ids: [UUID]) {
        for id in ids {
            guard let w = weekly.firstIndex(where: { $0.id == id }) else { continue }
            weekly[w].completedCount = max(weekly[w].completedCount - 1, weekly[w].manualCount, 0)
        }
    }

    // MARK: - Today: one-off tasks

    /// Adds a one-off Today task. `completed: true` logs a spontaneous win in one step: it's added already
    /// checked, which drops its keepsake and counts toward the pillar's weekly goals.
    func addDaily(title: String, pillar: Pillar, completed: Bool = false) {
        rolloverIfNeeded()
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let goal = DailyGoal(title: title, pillar: pillar)
        daily.append(goal)
        if completed {
            toggleDaily(goal.id)
        } else {
            save()
        }
    }

    /// Checking drops the pillar's keepsake (the only drop) and counts toward that pillar's flexible weekly goals;
    /// unchecking undoes both.
    func toggleDaily(_ id: DailyGoal.ID) {
        rolloverIfNeeded()
        guard let index = daily.firstIndex(where: { $0.id == id }) else { return }
        var goal = daily[index]
        if goal.isCompleted {
            if let itemID = goal.spawnedItemID { jar.popOutItem(id: itemID) }
            releaseKeepsake(itemID: goal.spawnedItemID)
            uncountSession(goal.countedWeeklyIDs)
            removeCompletion(goal.logEntryID)
            goal.spawnedItemID = nil
            goal.countedWeeklyIDs = []
            goal.logEntryID = nil
            goal.isCompleted = false
        } else {
            let entryID = recordCompletion(title: goal.title, pillar: goal.pillar)
            goal.spawnedItemID = payOut(goalID: goal.id, pillar: goal.pillar, entryID: entryID)
            goal.countedWeeklyIDs = countSession(for: goal.pillar)
            payWeeklyQuests(raised: goal.countedWeeklyIDs)
            goal.logEntryID = entryID
            goal.isCompleted = true
        }
        daily[index] = goal
        save()
    }

    /// Removes the goal. A keepsake it dropped today comes back out; earlier days' items stay.
    /// Undoable for a few seconds (undo drops the keepsake again if the jar has room).
    func deleteDaily(_ id: DailyGoal.ID) {
        guard let index = daily.firstIndex(where: { $0.id == id }) else { return }
        var goal = daily.remove(at: index)
        var released: [ReleasedKeepsake] = []
        if let claim = releaseIfTodays(goal.spawnedItemID) {
            goal.spawnedItemID = nil
            released.append(.daily(entryID: claim.entryID))
        }
        rememberDeletion(.daily(goal, index: index), releasing: released)
        save()
    }

    // MARK: - Today: weekly goals

    /// Checking a weekly goal in Today drops one keepsake and counts the session (on it and on the pillar's
    /// Any-day weekly goals); unchecking pops the item out and takes the session back.
    func toggleInToday(_ id: WeeklyGoal.ID) {
        rolloverIfNeeded()
        guard let index = weekly.firstIndex(where: { $0.id == id }) else { return }
        if let check = weekly[index].todayCheck, check.day == today.key {
            if let itemID = check.spawnedItemID { jar.popOutItem(id: itemID) }
            releaseKeepsake(itemID: check.spawnedItemID)
            weekly[index].todayCheck = nil
            uncountSession(check.countedWeeklyIDs)
            removeCompletion(check.logEntryID)
        } else {
            let goal = weekly[index]
            let entryID = recordCompletion(title: goal.title, pillar: goal.pillar)
            let itemID = payOut(goalID: id, pillar: goal.pillar, entryID: entryID)
            let counted = countSession(for: goal.pillar, scheduledGoal: id)
            payWeeklyQuests(raised: counted)
            weekly[index].todayCheck = TodayCheck(day: today.key, spawnedItemID: itemID, countedWeeklyIDs: counted, logEntryID: entryID)
        }
        save()
    }

    // MARK: - Weekly goals

    nonisolated static let targetRange = 1...14

    /// `scheduledDays` (1 = Sun … 7 = Sat) are the days it appears in Today; empty keeps it a flexible counter.
    func addWeekly(title: String, pillar: Pillar, target: Int, scheduledDays: Set<Int> = []) {
        rolloverIfNeeded()
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        var goal = WeeklyGoal(title: title, pillar: pillar, targetCount: target.clamped(to: Self.targetRange),
                              scheduledDays: scheduledDays.intersection(Weekdays.all))
        goal.createdWeekID = today.weekID
        weekly.append(goal)
        save()
    }

    /// Only the title changes: the count, the charms and the month's log stay as they are. A blank title is ignored.
    func renameWeekly(_ id: WeeklyGoal.ID, to title: String) {
        rolloverIfNeeded()
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = weekly.firstIndex(where: { $0.id == id }), weekly[index].title != title else { return }
        weekly[index].title = title
        save()
    }

    /// Changes a weekly goal's target. What's already done this week stays done, and every charm it dropped stays
    /// in the jar: lowered below the count, it simply reads as over target (4/3). The edit itself pays nothing,
    /// and this week's target bonus is spent (paid or not), so the new target earns its bonus from next week.
    func setTarget(_ id: WeeklyGoal.ID, to target: Int) {
        rolloverIfNeeded()
        let target = target.clamped(to: Self.targetRange)
        guard let index = weekly.firstIndex(where: { $0.id == id }), weekly[index].targetCount != target else { return }
        weekly[index].targetCount = target
        let key = "\(today.weekID)|\(id.uuidString)"
        if !paidWeeklyQuests.contains(key) { paidWeeklyQuests.append(key) }
        save()
    }

    /// Logs one standalone session (up to the target) and drops a keepsake.
    func logSession(_ id: WeeklyGoal.ID) {
        rolloverIfNeeded()
        guard let index = weekly.firstIndex(where: { $0.id == id }),
              weekly[index].completedCount < weekly[index].targetCount else { return }
        weekly[index].completedCount += 1
        weekly[index].manualCount += 1
        let entryID = recordCompletion(title: weekly[index].title, pillar: weekly[index].pillar)
        weekly[index].manualLogEntryIDs.append(entryID)
        if let itemID = payOut(goalID: id, pillar: weekly[index].pillar, entryID: entryID) {
            weekly[index].spawnedItemIDs.append(itemID)
        }
        payWeeklyQuests(raised: [id])
        save()
    }

    /// Undoes the last session logged with + and pops out its keepsake. Sessions counted from Today checks are
    /// undone by unchecking them instead.
    func undoSession(_ id: WeeklyGoal.ID) {
        rolloverIfNeeded()
        guard let index = weekly.firstIndex(where: { $0.id == id }), weekly[index].manualCount > 0 else { return }
        weekly[index].manualCount -= 1
        weekly[index].completedCount = max(weekly[index].completedCount - 1, 0)
        // Sessions from before the month log existed have no entry to remove.
        var entryID: UUID?
        if weekly[index].manualLogEntryIDs.count > weekly[index].manualCount {
            entryID = weekly[index].manualLogEntryIDs.popLast()
            removeCompletion(entryID)
        }
        if let itemID = keepsakeItem(forEntry: entryID), let at = weekly[index].spawnedItemIDs.firstIndex(of: itemID) {
            // This session was a day's keepsake: take out exactly that item.
            weekly[index].spawnedItemIDs.remove(at: at)
            jar.popOutItem(id: itemID)
            releaseKeepsake(itemID: itemID)
        } else if weekly[index].spawnedItemIDs.count > weekly[index].manualCount,
                  let itemID = weekly[index].spawnedItemIDs.popLast() {
            // Sessions from before the daily cap each dropped an item; overflow sessions dropped none, and a session
            // logged while the jar was held dropped nothing, so the ids can trail the count.
            jar.popOutItem(id: itemID)
        }
        save()
    }

    /// Removes the goal. Keepsakes it dropped today come back out; earlier days' items stay.
    /// Undoable for a few seconds.
    func deleteWeekly(_ id: WeeklyGoal.ID) {
        guard let index = weekly.firstIndex(where: { $0.id == id }) else { return }
        var goal = weekly.remove(at: index)
        var released: [ReleasedKeepsake] = []
        if let claim = releaseIfTodays(goal.todayCheck?.spawnedItemID) {
            goal.todayCheck?.spawnedItemID = nil
            released.append(.todayCheck(entryID: claim.entryID))
        }
        for itemID in goal.spawnedItemIDs {
            if let claim = releaseIfTodays(itemID) {
                goal.spawnedItemIDs.removeAll { $0 == itemID }
                released.append(.session(entryID: claim.entryID))
            }
        }
        rememberDeletion(.weekly(goal, index: index), releasing: released)
        save()
    }

    // MARK: - Undo delete

    /// Puts the last deleted goal back where it was, unchanged: still checked (or counted), still linked to the
    /// items it dropped, so unchecking or − afterwards pops them out as usual.
    func undoLastDelete() {
        rolloverIfNeeded()
        guard let deleted = lastDeleted else { return }
        let released = lastDeletedKeepsakes
        switch deleted {
        case .daily(var goal, let index):
            for case .daily(let entry) in released {
                goal.spawnedItemID = reclaimKeepsake(goalID: goal.id, pillar: goal.pillar, entryID: entry)
            }
            daily.insert(goal, at: min(max(index, 0), daily.count))
        case .weekly(var goal, let index):
            for keepsake in released {
                switch keepsake {
                case .todayCheck(let entry):
                    goal.todayCheck?.spawnedItemID = reclaimKeepsake(goalID: goal.id, pillar: goal.pillar, entryID: entry)
                case .session(let entry):
                    if let itemID = reclaimKeepsake(goalID: goal.id, pillar: goal.pillar, entryID: entry) {
                        goal.spawnedItemIDs.append(itemID)
                    }
                case .daily: break
                }
            }
            weekly.insert(goal, at: min(max(index, 0), weekly.count))
        }
        expireUndo()
        save()
    }

    /// Only the latest delete is undoable; a new delete replaces it and restarts the timer.
    private func rememberDeletion(_ deleted: DeletedGoal, releasing released: [ReleasedKeepsake] = []) {
        lastDeleted = deleted
        lastDeletedKeepsakes = released
        if let undoManager {
            undoManager.removeAllActions(withTarget: self)
            undoManager.registerUndo(withTarget: self) { store in
                MainActor.assumeIsolated { store.undoLastDelete() }
            }
            undoManager.setActionName("Delete Goal")
        }
        undoExpiry?.cancel()
        undoExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.undoWindow)
            guard !Task.isCancelled else { return }
            self?.expireUndo()
        }
    }

    private func expireUndo() {
        undoExpiry?.cancel()
        undoExpiry = nil
        lastDeleted = nil
        lastDeletedKeepsakes = []
        // Drop the Edit › Undo entry too, unless it's the one running right now.
        if let undoManager, !undoManager.isUndoing { undoManager.removeAllActions(withTarget: self) }
    }

    // MARK: - Persistence

    /// Writes goals plus the jar's current contents. Small and atomic, so it runs on every change.
    func save() {
        guard let fileURL else { return }
        let state = GrainState(daily: daily, weekly: weekly, jarItems: jar.savedItems(),
                               lastActiveDate: today.key, weekID: today.weekID, activeMonthID: activeMonthID,
                               activeMonthEntries: activeMonthEntries, archivedMonths: archivedMonths,
                               coins: coins, dailyPayouts: dailyPayouts, sealedMonthsPaid: sealedMonthsPaid,
                               paidWeeklyQuests: paidWeeklyQuests, unlockedShopItemIDs: unlockedShopItemIDs.sorted(),
                               equippedShopItems: equippedShopItems, goalsReviewedMonthID: goalsReviewedMonthID,
                               weekLog: weekLog)
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(state).write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Could not save \(fileURL.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func load(from fileURL: URL?, logger: Logger) -> GrainState {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else { return GrainState() }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(GrainState.self, from: Data(contentsOf: fileURL))
        } catch {
            // Keep the unreadable file for inspection instead of overwriting it on the next save.
            let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            logger.error("Could not read saved state (moved to \(aside.lastPathComponent, privacy: .public)): \(error.localizedDescription, privacy: .public)")
            return GrainState()
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
