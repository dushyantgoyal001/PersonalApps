import Foundation

// MARK: - Types

enum HabitType: String, Codable, CaseIterable, Identifiable {
    case daily, weekly, monthly

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// Short unit shown next to the flame: 12d, 5w, 3m
    var unit: String {
        switch self {
        case .daily: return "d"
        case .weekly: return "w"
        case .monthly: return "m"
        }
    }

    var word: String {
        switch self {
        case .daily: return "day"
        case .weekly: return "week"
        case .monthly: return "month"
        }
    }

    var component: Calendar.Component {
        switch self {
        case .daily: return .day
        case .weekly: return .weekOfYear
        case .monthly: return .month
        }
    }

    var maxGoal: Int {
        switch self {
        case .daily: return 20
        case .weekly: return 7
        case .monthly: return 31
        }
    }

    func goalDescription(_ goal: Int) -> String {
        if goal == 1 { return "Once a \(word)" }
        return "\(goal) times a \(word)"
    }
}

enum PeriodStatus: Equatable {
    case met, exception, paused, pending, missed, notStarted
}

struct PauseSpan: Equatable {
    var start: Date      // start of day
    var end: Date?       // start of day, inclusive. nil = until resumed
}

/// Plain copy of a habit's data, so the rules can be tested without the database.
struct HabitSnapshot {
    var type: HabitType
    var goal: Int
    var createdAt: Date
    var maxExceptionsPerMonth: Int
    var checkIns: [Date: Int]      // start of day -> count
    var exceptions: Set<Date>      // start of the exception period (day, week or month)
    var pauses: [PauseSpan]
    var crossed: Set<Date> = []    // start of day, daily habits only
    var skipped: Set<Date> = []    // skipped on purpose, daily habits only
}

struct StreakInfo: Equatable {
    var current: Int
    var best: Int
    /// True when the latest finished period was saved by an exception (blue flame).
    var isIce: Bool
}

struct ExceptionPlan: Equatable {
    var periods: [Date]
    var maxPerMonth: Int
    var left: Int          // exceptions left after adding these, in the tightest month
    var allowed: Bool
}

// MARK: - Engine

struct HabitEngine {
    var calendar: Calendar

    static func make(weekStart: Int) -> HabitEngine {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.firstWeekday = weekStart
        return HabitEngine(calendar: c)
    }

    // Periods

    func periodStart(_ date: Date, _ type: HabitType) -> Date {
        let day = calendar.startOfDay(for: date)
        switch type {
        case .daily:
            return day
        case .weekly:
            return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? day
        case .monthly:
            return calendar.dateInterval(of: .month, for: date)?.start ?? day
        }
    }

    func shift(_ start: Date, _ type: HabitType, by n: Int) -> Date {
        calendar.date(byAdding: type.component, value: n, to: start) ?? start
    }

    func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    func periodCounts(_ s: HabitSnapshot) -> [Date: Int] {
        var result: [Date: Int] = [:]
        for (day, count) in s.checkIns {
            result[periodStart(day, s.type), default: 0] += count
        }
        return result
    }

    func count(_ s: HabitSnapshot, inPeriod p: Date) -> Int {
        periodCounts(s)[p] ?? 0
    }

    // Pauses

    func isPaused(_ s: HabitSnapshot, on day: Date) -> Bool {
        let d = calendar.startOfDay(for: day)
        return s.pauses.contains { $0.start <= d && ($0.end.map { $0 >= d } ?? true) }
    }

    func isPausedDuring(_ s: HabitSnapshot, period p: Date) -> Bool {
        let next = shift(p, s.type, by: 1)
        return s.pauses.contains { $0.start < next && ($0.end.map { $0 >= p } ?? true) }
    }

    // Status

    func status(_ s: HabitSnapshot, period p: Date, today: Date, counts: [Date: Int]? = nil) -> PeriodStatus {
        let first = periodStart(s.createdAt, s.type)
        if p < first { return .notStarted }
        let c = (counts ?? periodCounts(s))[p] ?? 0
        if c >= s.goal { return .met }
        if s.exceptions.contains(p) { return .exception }
        if s.type == .daily, s.skipped.contains(p) { return .paused }
        if s.type == .daily, s.crossed.contains(p) { return .missed }
        if isPausedDuring(s, period: p) { return .paused }
        if p >= periodStart(today, s.type) { return .pending }
        return .missed
    }

    // Streaks

    func streak(_ s: HabitSnapshot, today: Date) -> StreakInfo {
        let counts = periodCounts(s)
        let first = periodStart(s.createdAt, s.type)
        let current = periodStart(today, s.type)

        // Current streak: walk back from the current period.
        var count = 0
        var firstResolved: PeriodStatus?
        var p = current
        walk: while p >= first {
            switch status(s, period: p, today: today, counts: counts) {
            case .met:
                count += 1
                if firstResolved == nil { firstResolved = .met }
            case .exception:
                if firstResolved == nil { firstResolved = .exception }
            case .paused, .pending:
                break
            case .missed, .notStarted:
                break walk
            }
            p = shift(p, s.type, by: -1)
        }

        // Best streak: walk forward from the first period.
        var best = 0
        var run = 0
        p = first
        while p <= current {
            switch status(s, period: p, today: today, counts: counts) {
            case .met:
                run += 1
                best = max(best, run)
            case .missed:
                run = 0
            default:
                break
            }
            p = shift(p, s.type, by: 1)
        }

        return StreakInfo(current: count, best: max(best, count), isIce: firstResolved == .exception && count > 0)
    }

    // Day complete

    /// A day is complete when every daily habit due that day is done (an exception counts as done).
    /// Weekly and monthly habits do not block it.
    func isDayComplete(_ snapshots: [HabitSnapshot], day: Date, today: Date) -> Bool {
        let d = calendar.startOfDay(for: day)
        var eligible = 0
        for s in snapshots where s.type == .daily {
            switch status(s, period: d, today: today) {
            case .met, .exception: eligible += 1
            case .pending, .missed: return false
            case .paused, .notStarted: continue
            }
        }
        return eligible > 0
    }

    // Exceptions

    func exceptionsUsed(_ s: HabitSnapshot, inMonthOf date: Date) -> Int {
        let m = monthStart(date)
        return s.exceptions.filter { monthStart($0) == m }.count
    }

    /// Works out which periods an exception from `from` to `to` would cover, and how many are left.
    func exceptionPlan(_ s: HabitSnapshot, from: Date, to: Date) -> ExceptionPlan {
        let first = periodStart(s.createdAt, s.type)
        let counts = periodCounts(s)
        var periods: [Date] = []
        var day = calendar.startOfDay(for: from)
        let end = calendar.startOfDay(for: max(from, to))
        while day <= end {
            let p = periodStart(day, s.type)
            if p >= first, !periods.contains(p), !s.exceptions.contains(p), (counts[p] ?? 0) < s.goal {
                periods.append(p)
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(86_400)
        }

        var added: [Date: Int] = [:]
        for p in periods { added[monthStart(p), default: 0] += 1 }

        var left = s.maxExceptionsPerMonth - exceptionsUsed(s, inMonthOf: from)
        if !added.isEmpty {
            left = s.maxExceptionsPerMonth
            for (month, n) in added {
                let used = s.exceptions.filter { monthStart($0) == month }.count
                left = min(left, s.maxExceptionsPerMonth - used - n)
            }
        }
        return ExceptionPlan(periods: periods, maxPerMonth: s.maxExceptionsPerMonth, left: left,
                             allowed: !periods.isEmpty && left >= 0)
    }
}

// MARK: - Attendance and complete days

struct Attendance: Equatable {
    var percent: Int       // 0...100
    var done: Int
    var due: Int
}

extension HabitType {
    /// How many periods the attendance % looks back: 30 days, 12 weeks, 6 months.
    var attendanceWindow: Int {
        switch self {
        case .daily: return 30
        case .weekly: return 12
        case .monthly: return 6
        }
    }
}

extension HabitEngine {
    /// Done periods out of due periods in the window. Exceptions and paused periods are left out,
    /// and so is the current period if it is still open. Returns nil when nothing was due yet.
    func attendance(_ s: HabitSnapshot, today: Date) -> Attendance? {
        let counts = periodCounts(s)
        let current = periodStart(today, s.type)
        var done = 0, missed = 0
        for i in 0..<s.type.attendanceWindow {
            let p = shift(current, s.type, by: -i)
            switch status(s, period: p, today: today, counts: counts) {
            case .met: done += 1
            case .missed: missed += 1
            case .pending:
                // The open period counts only once it is done, never against you.
                break
            default: break
            }
        }
        let due = done + missed
        guard due > 0 else { return nil }
        return Attendance(percent: Int((Double(done) / Double(due) * 100).rounded()), done: done, due: due)
    }

    /// Days in the month of `month` on which every daily habit was done.
    func completeDays(_ snapshots: [HabitSnapshot], inMonthOf month: Date, today: Date) -> Set<Date> {
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return [] }
        var result: Set<Date> = []
        var day = interval.start
        let t = calendar.startOfDay(for: today)
        while day < interval.end, day <= t {
            if isDayComplete(snapshots, day: day, today: today) { result.insert(day) }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? interval.end
        }
        return result
    }
}

// MARK: - Long-term goal

struct GoalProgress: Equatable {
    var done: Int
    var total: Int
    var reached: Bool { total > 0 && done >= total }
    var fraction: Double { total > 0 ? min(Double(done) / Double(total), 1) : 0 }
}

extension HabitEngine {
    /// Periods where the habit was done (goal met), against the long-term goal. nil when no long-term goal is set.
    func goalProgress(_ s: HabitSnapshot, totalGoal: Int) -> GoalProgress? {
        guard totalGoal > 0 else { return nil }
        let done = periodCounts(s).values.filter { $0 >= s.goal }.count
        return GoalProgress(done: done, total: totalGoal)
    }
}

// MARK: - Week view

extension HabitEngine {
    /// Days done this week, out of 7, for the week that contains `day`.
    func weekProgress(_ s: HabitSnapshot, containing day: Date, today: Date) -> (done: Int, total: Int) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: day) else { return (0, 7) }
        let counts = periodCounts(s)
        var d = week.start
        var done = 0
        let last = calendar.startOfDay(for: today)
        while d < week.end, d <= last {
            if status(s, period: d, today: today, counts: counts) == .met { done += 1 }
            d = calendar.date(byAdding: .day, value: 1, to: d) ?? week.end
        }
        return (done, 7)
    }
}
