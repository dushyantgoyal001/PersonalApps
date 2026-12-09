import Foundation
import SwiftData

/// What the widgets show: today's habits and how many are done.
struct TodaySummary {
    struct Item: Identifiable {
        var id: String
        var name: String
        var done: Bool
    }
    var items: [Item]
    var doneCount: Int { items.filter(\.done).count }
    var total: Int { items.count }

    @MainActor
    static func load() -> TodaySummary {
        let context = ModelContext(AppData.container)
        let habits = (try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        var items: [Item] = []
        let active = habits.filter { !$0.archived }
        for h in engine.focusHabits(active, today: today) {
            let s = h.snapshot(calendar: engine.calendar)
            let st = engine.status(s, period: engine.periodStart(today, h.type), today: today)
            items.append(Item(id: h.id.uuidString, name: h.name, done: st == .met || st == .exception || st == .paused))
        }
        // Open habits first, like the Today screen.
        items = items.filter { !$0.done } + items.filter(\.done)
        return TodaySummary(items: items)
    }
}
