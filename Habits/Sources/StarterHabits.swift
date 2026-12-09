import Foundation
import SwiftData
import CryptoKit

/// My starting list. Adding it twice does nothing: habits that already exist are skipped.
enum StarterHabits {
    static let list: [(name: String, type: HabitType, goal: Int)] = [
        ("Deep work, 90 min", .daily, 1),
        ("No phone, first 60 min", .daily, 1),
        ("Write top 3 priorities", .daily, 1),
        ("Track calories and protein", .daily, 1),
        ("Walk 8,000 steps", .daily, 1),
        ("Guitar practice, 20 min", .daily, 1),
        ("Read 10 pages", .daily, 1),
        ("Stretch, 10 min", .daily, 1),
        ("Screens off 10:30, in bed 11:00", .daily, 1),

        ("Strength training", .weekly, 4),
        ("Timed coding contest or mock interview", .weekly, 1),
        ("Call family", .weekly, 2),
        ("Sunday review, 30 min", .weekly, 1),

        ("Financial audit", .monthly, 1),
    ]

    /// Taken off the list. Removed again if they have no history.
    static let retired = ["Log daily expenses", "Read 1 engineering blog or case study"]

    /// Runs once per install: removes retired habits that were never used, and fills an empty app with the list.
    @MainActor
    static func setUpOnce(_ context: ModelContext) {
        let key = "starterSetup2"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let existing = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        for h in existing where retired.contains(h.name) && h.liveCheckIns.isEmpty { context.delete(h) }
        try? context.save()
        if existing.isEmpty { add(to: context) }
    }

    /// Same habit, same id on every device, so sync does not make copies.
    static func id(for name: String) -> UUID {
        let bytes = Array(Insecure.MD5.hash(data: Data("habits-starter:\(name)".utf8)))
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    @MainActor
    @discardableResult
    static func add(to context: ModelContext) -> Int {
        let existing = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        let names = Set(existing.map { $0.name.lowercased() })
        var order: [HabitType: Int] = [:]
        for t in HabitType.allCases {
            order[t] = (existing.filter { $0.type == t }.map(\.sortOrder).max() ?? -1) + 1
        }
        let today = Calendar.current.startOfDay(for: .now)
        var added = 0
        for item in list where !names.contains(item.name.lowercased()) {
            let h = Habit(name: item.name, type: item.type, goal: item.goal,
                          sortOrder: order[item.type] ?? 0, createdAt: today)
            h.id = id(for: item.name)
            context.insert(h)
            order[item.type, default: 0] += 1
            added += 1
        }
        try? context.save()
        return added
    }
}
