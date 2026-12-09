import Foundation
import SwiftData

@Model
final class Habit {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = HabitType.daily.rawValue
    var goal: Int = 1
    var maxExceptionsPerMonth: Int = 2
    var targetAttendance: Int = 80
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var archived: Bool = false
    var updatedAt: Date = Date()
    /// Long-term goal: finish this many days, weeks or months in total. 0 means no long-term goal.
    var totalGoal: Int = 0
    /// Tiny version of the habit, like "2 pages". Doing it counts as a done day.
    var minimumText: String = ""
    /// Pinned to today's focus (up to 3).
    var isPriority: Bool = false
    /// Routine this habit follows, like "after waking up". See StackAnchor.
    var stackAnchorRaw: String = ""
    /// Reminder time in minutes after midnight. -1 means none.
    var reminderMinutes: Int = -1

    @Relationship(deleteRule: .cascade, inverse: \CheckIn.habit) var checkIns: [CheckIn] = []
    @Relationship(deleteRule: .cascade, inverse: \ExceptionMark.habit) var exceptions: [ExceptionMark] = []
    @Relationship(deleteRule: .cascade, inverse: \Pause.habit) var pauses: [Pause] = []

    init(name: String, type: HabitType, goal: Int = 1, maxExceptionsPerMonth: Int = 2,
         sortOrder: Int = 0, createdAt: Date = Date()) {
        self.name = name
        self.typeRaw = type.rawValue
        self.goal = goal
        self.maxExceptionsPerMonth = maxExceptionsPerMonth
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    /// Records still in use. Unticked days and removed exceptions stay in the database for sync.
    var liveCheckIns: [CheckIn] { checkIns.filter { $0.count > 0 } }
    var liveExceptions: [ExceptionMark] { exceptions.filter { !$0.removed } }
    var livePauses: [Pause] { pauses.filter { !$0.removed } }
    var liveCrosses: [CheckIn] { checkIns.filter { $0.crossed && $0.count == 0 } }
    var liveSkips: [CheckIn] { checkIns.filter { $0.skipped && $0.count == 0 } }
    var anchor: StackAnchor { StackAnchor(rawValue: stackAnchorRaw) ?? .none }

    func touch() { updatedAt = Date() }

    var type: HabitType {
        get { HabitType(rawValue: typeRaw) ?? .daily }
        set { typeRaw = newValue.rawValue }
    }

    func snapshot(calendar: Calendar) -> HabitSnapshot {
        var counts: [Date: Int] = [:]
        for c in liveCheckIns { counts[calendar.startOfDay(for: c.date), default: 0] += c.count }
        return HabitSnapshot(
            type: type,
            goal: goal,
            createdAt: createdAt,
            maxExceptionsPerMonth: maxExceptionsPerMonth,
            checkIns: counts,
            exceptions: Set(liveExceptions.map { $0.date }),
            pauses: livePauses.map { PauseSpan(start: $0.start, end: $0.end) },
            crossed: Set(liveCrosses.map { calendar.startOfDay(for: $0.date) }),
            skipped: Set(liveSkips.map { calendar.startOfDay(for: $0.date) })
        )
    }
}

@Model
final class CheckIn {
    var date: Date = Date()
    var count: Int = 0
    /// Day marked as missed on purpose (X). Only for daily habits. Cleared when you tick the day.
    var crossed: Bool = false
    /// Done with the small version of the habit.
    var minimal: Bool = false
    /// Skipped on purpose. Does not break the streak.
    var skipped: Bool = false
    var skipReason: String = ""
    var updatedAt: Date = Date()
    var habit: Habit?

    init(date: Date, count: Int) {
        self.date = date
        self.count = count
    }
}

@Model
final class ExceptionMark {
    /// Start of the day, week or month this exception covers.
    var date: Date = Date()
    var removed: Bool = false
    var updatedAt: Date = Date()
    var habit: Habit?

    init(date: Date) { self.date = date }
}

@Model
final class Pause {
    var start: Date = Date()
    var end: Date?
    var removed: Bool = false
    var updatedAt: Date = Date()
    var habit: Habit?

    init(start: Date, end: Date?) {
        self.start = start
        self.end = end
    }
}

/// Habits deleted on this device. Sync sends these so the other device deletes them too.
enum SyncTombstones {
    private static let key = "syncTombstones"

    static func all() -> [String: Date] {
        let raw = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        return raw.mapValues { Date(timeIntervalSince1970: $0) }
    }

    static func save(_ map: [String: Date]) {
        UserDefaults.standard.set(map.mapValues { $0.timeIntervalSince1970 }, forKey: key)
    }

    static func record(_ id: UUID) {
        var map = all()
        map[id.uuidString] = Date()
        save(map)
    }
}

/// A routine a habit can follow. Gives the habit a default reminder time.
enum StackAnchor: String, CaseIterable, Identifiable {
    case none = "", wake, breakfast, work, sleep

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "None"
        case .wake: return "After waking up"
        case .breakfast: return "After breakfast"
        case .work: return "After work"
        case .sleep: return "Before sleeping"
        }
    }
    /// Default reminder time (minutes after midnight).
    var defaultMinutes: Int? {
        switch self {
        case .none: return nil
        case .wake: return 7 * 60 + 30
        case .breakfast: return 9 * 60
        case .work: return 18 * 60 + 30
        case .sleep: return 22 * 60 + 30
        }
    }
}

extension HabitEngine {
    /// Today's focus: pinned habits first, then the open daily habits you keep best. Up to `limit`.
    /// Ranked by history up to yesterday, so the list does not shuffle when you tick something.
    func focusHabits(_ habits: [Habit], today: Date, limit: Int = 3) -> [Habit] {
        let day = calendar.startOfDay(for: today)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        let live = habits.filter { h in
            !h.archived && calendar.startOfDay(for: h.createdAt) <= day
                && !isPaused(h.snapshot(calendar: calendar), on: day)
        }
        var result = live.filter(\.isPriority).sorted { $0.sortOrder < $1.sortOrder }.prefix(limit).map { $0 }
        if result.count < limit {
            var scored: [(habit: Habit, percent: Int)] = []
            for h in live where !h.isPriority && h.type == .daily {
                let a = attendance(h.snapshot(calendar: calendar), today: yesterday)
                scored.append((h, a?.percent ?? 0))
            }
            scored.sort { x, y in
                if x.percent != y.percent { return x.percent > y.percent }
                return x.habit.sortOrder < y.habit.sortOrder
            }
            for item in scored where result.count < limit { result.append(item.habit) }
        }
        return result
    }
}
