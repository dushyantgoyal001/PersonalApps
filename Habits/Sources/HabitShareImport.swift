import Foundation
import SwiftData

/// Reads a HabitShare export: Habit,Date,Status,Comment. success = tick, fail = X, skip = ignored.
enum HabitShareImport {
    struct Result { var habitsAdded = 0, ticks = 0, crosses = 0, skipped = 0 }

    @MainActor
    static func run(csv: String, into context: ModelContext, calendar: Calendar = .current) -> Result {
        var result = Result()
        let fmt = DateFormatter()
        fmt.calendar = calendar
        fmt.timeZone = calendar.timeZone
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"

        var byHabit: [String: [(Date, String)]] = [:]
        var names: [String: String] = [:]
        for line in csv.split(whereSeparator: \.isNewline).dropFirst() {
            let cols = line.split(separator: ",", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard cols.count >= 3, let date = fmt.date(from: cols[1].trimmingCharacters(in: .whitespaces)) else { continue }
            let name = cols[0].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            names[key] = names[key] ?? name
            byHabit[key, default: []].append((calendar.startOfDay(for: date), cols[2].trimmingCharacters(in: .whitespaces).lowercased()))
        }

        var habits = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        var order = (habits.map(\.sortOrder).max() ?? -1) + 1
        let engine = HabitEngine(calendar: calendar)
        for (key, rows) in byHabit.sorted(by: { $0.key < $1.key }) {
            let habit: Habit
            if let h = habits.first(where: { $0.typeRaw == HabitType.daily.rawValue && $0.name.lowercased() == key }) {
                habit = h
            } else {
                habit = Habit(name: names[key] ?? key, type: .daily, sortOrder: order,
                              createdAt: rows.map(\.0).min() ?? calendar.startOfDay(for: .now))
                context.insert(habit)
                habits.append(habit)
                order += 1
                result.habitsAdded += 1
            }
            if let first = rows.map(\.0).min(), first < habit.createdAt { habit.createdAt = first; habit.touch() }
            let actions = HabitActions(context: context, engine: engine)
            for (day, status) in rows {
                switch status {
                case "success":
                    if actions.count(habit, on: day) == 0 { actions.setCount(habit, on: day, to: habit.goal); result.ticks += 1 }
                case "fail":
                    if actions.count(habit, on: day) == 0, !actions.isCrossed(habit, on: day) {
                        actions.setCrossed(habit, on: day, to: true); result.crosses += 1
                    }
                default:
                    result.skipped += 1
                }
            }
        }
        try? context.save()
        return result
    }
}
