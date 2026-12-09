import Foundation
import SwiftData
import WidgetKit

struct TapResult {
    var previous: Int
    var new: Int
}

@MainActor
struct HabitActions {
    let context: ModelContext
    let engine: HabitEngine

    private func save() {
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        NotificationScheduler.rebuild(context)
    }

    func checkIn(_ h: Habit, on day: Date) -> CheckIn? {
        h.checkIns.first { engine.calendar.isDate($0.date, inSameDayAs: day) }
    }

    func count(_ h: Habit, on day: Date) -> Int {
        checkIn(h, on: day)?.count ?? 0
    }

    func setCount(_ h: Habit, on day: Date, to n: Int, minimal: Bool = false) {
        let d = engine.calendar.startOfDay(for: day)
        if let ci = checkIn(h, on: d) {
            // Kept at 0 instead of deleted, so sync can tell "unticked" from "never ticked".
            ci.count = max(n, 0)
            if n > 0 { ci.crossed = false; ci.skipped = false; ci.skipReason = "" }
            ci.minimal = n > 0 && minimal
            ci.updatedAt = Date()
        } else if n > 0 {
            let ci = CheckIn(date: d, count: n)
            ci.minimal = minimal
            context.insert(ci)
            ci.habit = h
        }
        save()
    }

    func isCrossed(_ h: Habit, on day: Date) -> Bool {
        checkIn(h, on: day).map { $0.crossed && $0.count == 0 } ?? false
    }

    /// Marks a day as missed on purpose (X), or clears the mark. Marking clears any ticks for that day.
    func setCrossed(_ h: Habit, on day: Date, to crossed: Bool) {
        let d = engine.calendar.startOfDay(for: day)
        if let ci = checkIn(h, on: d) {
            ci.crossed = crossed
            if crossed { ci.count = 0; ci.minimal = false; ci.skipped = false; ci.skipReason = "" }
            ci.updatedAt = Date()
        } else if crossed {
            let ci = CheckIn(date: d, count: 0)
            ci.crossed = true
            context.insert(ci)
            ci.habit = h
        }
        save()
    }

    /// Done with the small version. Counts as a done day.
    func setMinimal(_ h: Habit, on day: Date) {
        setCount(h, on: day, to: max(h.goal, 1), minimal: true)
    }

    func isSkipped(_ h: Habit, on day: Date) -> Bool {
        checkIn(h, on: day).map { $0.skipped && $0.count == 0 } ?? false
    }

    /// Skips a day on purpose, with an optional reason. A skipped day does not break the streak.
    func setSkipped(_ h: Habit, on day: Date, skipped: Bool, reason: String = "") {
        let d = engine.calendar.startOfDay(for: day)
        if let ci = checkIn(h, on: d) {
            ci.skipped = skipped
            ci.skipReason = skipped ? reason : ""
            if skipped { ci.count = 0; ci.crossed = false; ci.minimal = false }
            ci.updatedAt = Date()
        } else if skipped {
            let ci = CheckIn(date: d, count: 0)
            ci.skipped = true
            ci.skipReason = reason
            context.insert(ci)
            ci.habit = h
        }
        save()
    }

    /// Pins a habit to today's focus. Keeps at most 3 pinned: the oldest pin drops off.
    func togglePriority(_ h: Habit) {
        if h.isPriority {
            h.isPriority = false
        } else {
            let all = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
            let pinned = all.filter { $0.isPriority && !$0.archived }.sorted { $0.updatedAt < $1.updatedAt }
            if pinned.count >= 3, let first = pinned.first { first.isPriority = false; first.touch() }
            h.isPriority = true
        }
        h.touch()
        save()
    }

    /// One tap. Daily habits with a count go up by one and reset after the goal.
    /// Everything else switches on and off.
    @discardableResult
    func tap(_ h: Habit, on day: Date) -> TapResult {
        let cur = count(h, on: day)
        let new: Int
        if h.type == .daily && h.goal > 1 {
            new = cur >= h.goal ? 0 : cur + 1
        } else {
            new = cur == 0 ? 1 : 0
        }
        setCount(h, on: day, to: new)
        return TapResult(previous: cur, new: new)
    }

    func addExceptions(_ h: Habit, periods: [Date]) {
        for p in periods {
            if let old = h.exceptions.first(where: { $0.date == p }) {
                old.removed = false
                old.updatedAt = Date()
            } else {
                let e = ExceptionMark(date: p)
                context.insert(e)
                e.habit = h
            }
        }
        save()
    }

    func removeException(_ e: ExceptionMark) {
        e.removed = true
        e.updatedAt = Date()
        save()
    }

    func pause(_ h: Habit, from start: Date, until end: Date?) {
        let p = Pause(start: engine.calendar.startOfDay(for: start),
                      end: end.map { engine.calendar.startOfDay(for: $0) })
        context.insert(p)
        p.habit = h
        save()
    }

    /// Ends any open pause as of yesterday, so the habit is active again today.
    func resume(_ h: Habit, today: Date) {
        let t = engine.calendar.startOfDay(for: today)
        let yesterday = engine.calendar.date(byAdding: .day, value: -1, to: t) ?? t
        for p in h.livePauses where p.end == nil || (p.end ?? t) >= t {
            if p.start > yesterday { p.removed = true } else { p.end = yesterday }
            p.updatedAt = Date()
        }
        save()
    }

    func delete(_ h: Habit) {
        SyncTombstones.record(h.id)
        context.delete(h)
        save()
    }
}
