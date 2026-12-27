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
    }
}

/// One completed goal or logged session, kept for the month's archive.
nonisolated struct CompletedLogEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var pillar: Pillar
    var completedAt: Date
}

/// A sealed month: what went into that month's jar. Shown as a labelled jar on the shelf.
nonisolated struct ArchivedMonth: Codable, Identifiable, Equatable {
    /// yyyy-MM, e.g. "2026-12".
    let id: String
    /// Short shelf label, e.g. "DEC".
    let label: String
    /// e.g. "December 2026".
    let fullTitle: String
    var entries: [CompletedLogEntry]

    init(id: String, entries: [CompletedLogEntry]) {
        self.id = id
        let names = Self.names(for: id)
        label = names.label
        fullTitle = names.fullTitle
        self.entries = entries
    }

    var pillarCounts: [Pillar: Int] {
        entries.reduce(into: [:]) { $0[$1.pillar, default: 0] += 1 }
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

/// Everything Grain keeps between launches.
nonisolated struct GrainState: Codable {
    var version = 4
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

    init(daily: [DailyGoal] = [], weekly: [WeeklyGoal] = [], jarItems: [SavedJarItem] = [],
         lastActiveDate: String? = nil, weekID: String? = nil, activeMonthID: String? = nil,
         activeMonthEntries: [CompletedLogEntry] = [], archivedMonths: [ArchivedMonth] = []) {
        self.daily = daily
        self.weekly = weekly
        self.jarItems = jarItems
        self.lastActiveDate = lastActiveDate
        self.weekID = weekID
        self.activeMonthID = activeMonthID
        self.activeMonthEntries = activeMonthEntries
        self.archivedMonths = archivedMonths
    }

    private enum CodingKeys: String, CodingKey {
        case version, daily, weekly, jarItems, lastActiveDate, weekID, activeMonthID, activeMonthEntries, archivedMonths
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
    /// The last deleted goal, restorable with `undoLastDelete()` for `undoWindow` after the delete.
    private(set) var lastDeleted: DeletedGoal?
    /// The window's undo manager (set by the sidebar), so ⌘Z / Edit › Undo can restore a deleted goal.
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?
    static let undoWindow: Duration = .seconds(5)

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(subsystem: "Grain", category: "GoalStore")

    /// `fileURL: nil` keeps everything in memory (previews and tests); `now` is injectable for tests.
    init(jar: JarSceneController = JarSceneController(), fileURL: URL? = GoalStore.defaultFileURL,
         now: @escaping () -> Date = Date.init) {
        self.jar = jar
        self.fileURL = fileURL
        self.now = now
        let state = Self.load(from: fileURL, logger: logger)
        let current = CalendarDay(now())
        daily = state.daily
        weekly = state.weekly
        today = current
        activeMonthID = state.activeMonthID ?? current.monthID
        activeMonthEntries = state.activeMonthEntries
        archivedMonths = state.archivedMonths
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
            changed = true
        }
        if previousWeek != current.weekID {
            for index in weekly.indices {
                weekly[index].completedCount = 0
                weekly[index].manualCount = 0
                weekly[index].spawnedItemIDs = []
            }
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
        if let index = archivedMonths.firstIndex(where: { $0.id == id }) {
            archivedMonths[index].entries += activeMonthEntries
        } else {
            archivedMonths.append(ArchivedMonth(id: id, entries: activeMonthEntries))
            archivedMonths.sort { $0.id < $1.id }
        }
        let sealed = archivedMonths.first { $0.id == id }!
        activeMonthEntries = []
        activeMonthID = CalendarDay(now()).monthID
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
    /// If the previous month is still waiting to be sealed, it's sealed first so months never mix.
    private func recordCompletion(title: String, pillar: Pillar) -> UUID {
        if needsMonthSeal { sealActiveMonth() }
        let current = CalendarDay(now()).monthID
        if activeMonthID != current { activeMonthID = current }  // empty month: nothing to keep
        let entry = CompletedLogEntry(title: title, pillar: pillar, completedAt: now())
        activeMonthEntries.append(entry)
        return entry.id
    }

    /// Takes a completion back out, wherever it's filed (a session logged late last month may already be sealed).
    private func removeCompletion(_ id: UUID?) {
        guard let id else { return }
        if let index = activeMonthEntries.firstIndex(where: { $0.id == id }) {
            activeMonthEntries.remove(at: index)
            return
        }
        for m in archivedMonths.indices {
            if let index = archivedMonths[m].entries.firstIndex(where: { $0.id == id }) {
                archivedMonths[m].entries.remove(at: index)
                return
            }
        }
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
            uncountSession(goal.countedWeeklyIDs)
            removeCompletion(goal.logEntryID)
            goal.spawnedItemID = nil
            goal.countedWeeklyIDs = []
            goal.logEntryID = nil
            goal.isCompleted = false
        } else {
            goal.spawnedItemID = jar.drop(goal.pillar.item)
            goal.countedWeeklyIDs = countSession(for: goal.pillar)
            goal.logEntryID = recordCompletion(title: goal.title, pillar: goal.pillar)
            goal.isCompleted = true
        }
        daily[index] = goal
        save()
    }

    /// Removes the goal; anything it already put in the jar stays there. Undoable for a few seconds.
    func deleteDaily(_ id: DailyGoal.ID) {
        guard let index = daily.firstIndex(where: { $0.id == id }) else { return }
        let goal = daily.remove(at: index)
        rememberDeletion(.daily(goal, index: index))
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
            weekly[index].todayCheck = nil
            uncountSession(check.countedWeeklyIDs)
            removeCompletion(check.logEntryID)
        } else {
            let goal = weekly[index]
            let itemID = jar.drop(goal.pillar.item)
            let counted = countSession(for: goal.pillar, scheduledGoal: id)
            let entryID = recordCompletion(title: goal.title, pillar: goal.pillar)
            weekly[index].todayCheck = TodayCheck(day: today.key, spawnedItemID: itemID, countedWeeklyIDs: counted, logEntryID: entryID)
        }
        save()
    }

    // MARK: - Weekly goals

    static let targetRange = 1...14

    /// `scheduledDays` (1 = Sun … 7 = Sat) are the days it appears in Today; empty keeps it a flexible counter.
    func addWeekly(title: String, pillar: Pillar, target: Int, scheduledDays: Set<Int> = []) {
        rolloverIfNeeded()
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        weekly.append(WeeklyGoal(title: title, pillar: pillar, targetCount: target.clamped(to: Self.targetRange),
                                 scheduledDays: scheduledDays.intersection(Weekdays.all)))
        save()
    }

    /// Logs one standalone session (up to the target) and drops a keepsake.
    func logSession(_ id: WeeklyGoal.ID) {
        rolloverIfNeeded()
        guard let index = weekly.firstIndex(where: { $0.id == id }),
              weekly[index].completedCount < weekly[index].targetCount else { return }
        weekly[index].completedCount += 1
        weekly[index].manualCount += 1
        if let itemID = jar.drop(weekly[index].pillar.item) {
            weekly[index].spawnedItemIDs.append(itemID)
        }
        weekly[index].manualLogEntryIDs.append(recordCompletion(title: weekly[index].title, pillar: weekly[index].pillar))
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
        if weekly[index].manualLogEntryIDs.count > weekly[index].manualCount {
            removeCompletion(weekly[index].manualLogEntryIDs.popLast())
        }
        // A session logged while the jar was held dropped nothing, so the ids can trail the count.
        if weekly[index].spawnedItemIDs.count > weekly[index].manualCount,
           let itemID = weekly[index].spawnedItemIDs.popLast() {
            jar.popOutItem(id: itemID)
        }
        save()
    }

    /// Removes the goal; its items stay in the jar. Undoable for a few seconds.
    func deleteWeekly(_ id: WeeklyGoal.ID) {
        guard let index = weekly.firstIndex(where: { $0.id == id }) else { return }
        let goal = weekly.remove(at: index)
        rememberDeletion(.weekly(goal, index: index))
        save()
    }

    // MARK: - Undo delete

    /// Puts the last deleted goal back where it was, unchanged: still checked (or counted), still linked to the
    /// items it dropped, so unchecking or − afterwards pops them out as usual.
    func undoLastDelete() {
        rolloverIfNeeded()
        guard let deleted = lastDeleted else { return }
        switch deleted {
        case .daily(let goal, let index):
            daily.insert(goal, at: min(max(index, 0), daily.count))
        case .weekly(let goal, let index):
            weekly.insert(goal, at: min(max(index, 0), weekly.count))
        }
        expireUndo()
        save()
    }

    /// Only the latest delete is undoable; a new delete replaces it and restarts the timer.
    private func rememberDeletion(_ deleted: DeletedGoal) {
        lastDeleted = deleted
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
        // Drop the Edit › Undo entry too, unless it's the one running right now.
        if let undoManager, !undoManager.isUndoing { undoManager.removeAllActions(withTarget: self) }
    }

    // MARK: - Persistence

    /// Writes goals plus the jar's current contents. Small and atomic, so it runs on every change.
    func save() {
        guard let fileURL else { return }
        let state = GrainState(daily: daily, weekly: weekly, jarItems: jar.savedItems(),
                               lastActiveDate: today.key, weekID: today.weekID, activeMonthID: activeMonthID,
                               activeMonthEntries: activeMonthEntries, archivedMonths: archivedMonths)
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
