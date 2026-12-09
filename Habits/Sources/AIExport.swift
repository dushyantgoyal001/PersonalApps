import Foundation
import SwiftData

/// A plain text summary to hand to an AI chat. Nothing leaves the Mac until you do it yourself.
enum AIExport {
    @MainActor
    static func markdown(_ context: ModelContext) -> String {
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        let cal = engine.calendar
        let today = cal.startOfDay(for: .now)
        let habits = ((try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? [])
            .filter { !$0.archived }
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]

        var out = "# Habit data\n\nExported \(day.string(from: today)). Week starts on \(AppData.weekStart == 2 ? "Monday" : "Sunday").\n\n"
        out += "Rules: a streak counts days, weeks or months in a row. An exception keeps a streak alive without adding to it. "
        out += "Attendance is done periods out of due periods (exceptions and paused periods left out).\n\n"
        out += "Ask me anything about this data: patterns, weak habits, best weekdays, what to change.\n\n"

        let snaps = habits.map { $0.snapshot(calendar: cal) }
        let monthComplete = engine.completeDays(snaps, inMonthOf: today, today: today).count
        out += "Complete days this month: \(monthComplete)\n\n"

        for (h, s) in zip(habits, snaps) {
            let streak = engine.streak(s, today: today)
            out += "## \(h.name)\n"
            out += "- Repeat: \(h.type.goalDescription(h.goal)) (since \(day.string(from: h.createdAt)))\n"
            out += "- Streak: \(streak.current) \(h.type.word)s (best \(streak.best))\(streak.isIce ? ", saved by an exception" : "")\n"
            if let a = engine.attendance(s, today: today) {
                out += "- Attendance: \(a.percent)% (\(a.done) of \(a.due) over the last \(h.type.attendanceWindow) \(h.type.word)s), target \(h.targetAttendance)%\n"
            }
            out += "- Exceptions allowed per month: \(h.maxExceptionsPerMonth)\n"

            // One line per period for the last 90 days / 26 weeks / 12 months.
            let n = h.type == .daily ? 90 : (h.type == .weekly ? 26 : 12)
            let counts = engine.periodCounts(s)
            var codes = ""
            for i in (0..<n).reversed() {
                let p = engine.shift(engine.periodStart(today, h.type), h.type, by: -i)
                switch engine.status(s, period: p, today: today, counts: counts) {
                case .met: codes += "X"
                case .exception: codes += "E"
                case .paused: codes += "P"
                case .missed: codes += "-"
                case .pending: codes += "."
                case .notStarted: codes += " "
                }
            }
            out += "- History, oldest to newest, one character per \(h.type.word) (X done, E exception, P paused, - missed, . open): `\(codes)`\n\n"
        }
        return out
    }
}
