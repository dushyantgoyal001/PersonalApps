import SwiftUI
import SwiftData

/// Four short lines about the last 7 days, for daily habits.
struct WeeklyReview {
    var percent: Int
    var done: Int
    var due: Int
    var best: (name: String, percent: Int)?
    var worst: (name: String, percent: Int)?
    var weakDay: String?
    var suggestion: String

    static func make(_ habits: [Habit], engine: HabitEngine, today: Date) -> WeeklyReview? {
        let cal = engine.calendar
        let daily = habits.filter { !$0.archived && $0.type == .daily }
        var done = 0, due = 0
        var per: [(Habit, Int, Int)] = []
        var byWeekday: [Int: (Int, Int)] = [:]   // weekday -> (done, due), last 28 days

        for h in daily {
            let s = h.snapshot(calendar: cal)
            let counts = engine.periodCounts(s)
            var hd = 0, hm = 0
            for back in 0..<28 {
                guard let day = cal.date(byAdding: .day, value: -back, to: today) else { continue }
                let st = engine.status(s, period: day, today: today, counts: counts)
                guard st == .met || st == .missed else { continue }
                let w = cal.component(.weekday, from: day)
                var cur = byWeekday[w] ?? (0, 0)
                cur.1 += 1
                if st == .met { cur.0 += 1 }
                byWeekday[w] = cur
                if back < 7 {
                    if st == .met { hd += 1 } else { hm += 1 }
                }
            }
            done += hd; due += hd + hm
            if hd + hm >= 3 { per.append((h, hd, hd + hm)) }
        }
        guard due > 0 else { return nil }

        let ranked = per.map { ($0.0, Int((Double($0.1) / Double($0.2) * 100).rounded()), $0.1) }
        let best = ranked.max { $0.1 == $1.1 ? $0.2 < $1.2 : $0.1 < $1.1 }
        let worst = ranked.filter { $0.1 < 100 }.min { $0.1 < $1.1 }

        var weak: String?
        let weekdays = byWeekday.filter { $0.value.1 >= 10 }
            .mapValues { Double($0.0) / Double($0.1) }
        if let low = weekdays.min(by: { $0.value < $1.value }), low.value < 0.6 {
            weak = cal.weekdaySymbols[low.key - 1]
        }

        let suggestion: String
        if let w = worst, w.1 < 40 {
            suggestion = w.0.minimumText.isEmpty
                ? "Give \"\(w.0.name)\" a small version, like 2 minutes. Or archive it for now."
                : "On low days, do the small version of \"\(w.0.name)\". It still counts."
        } else if let weak {
            suggestion = "\(weak)s are your weakest day. Keep that day light."
        } else {
            suggestion = "Keep the same plan next week."
        }
        return WeeklyReview(percent: Int((Double(done) / Double(due) * 100).rounded()), done: done, due: due,
                            best: best.map { ($0.0.name, $0.1) }, worst: worst.map { ($0.0.name, $0.1) },
                            weakDay: weak, suggestion: suggestion)
    }
}

struct WeeklyReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var habits: [Habit]
    @AppStorage("weekStart") private var weekStart = 2

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let r = WeeklyReview.make(habits, engine: engine, today: today)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Your week").font(.serif(32)).foregroundStyle(Theme.ink)
                    if let r {
                        line("Completed", "\(r.percent)%", "\(r.done) of \(r.due) days across your daily habits")
                        if let b = r.best { line("Most consistent", b.name, "\(b.percent)% this week") }
                        if let w = r.worst { line("Missed most", w.name, "\(w.percent)% this week") }
                        line("Pattern", r.weakDay.map { "\($0)s are hardest" } ?? "No weak day",
                             "Based on the last 4 weeks")
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Try this").font(.caption).foregroundStyle(Theme.mute)
                            Text(r.suggestion).font(.system(size: 17)).foregroundStyle(Theme.ink)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface2))
                    } else {
                        Text("Not enough days yet. Check back after a few days of use.").foregroundStyle(Theme.mute)
                    }
                }
                .padding(20)
            }
            .background(Theme.bg)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func line(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(Theme.mute)
            Text(value).font(.serif(26)).foregroundStyle(Theme.ink)
            Text(note).font(.caption).foregroundStyle(Theme.mute)
        }
    }
}
