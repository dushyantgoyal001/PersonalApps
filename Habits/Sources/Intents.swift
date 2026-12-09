import AppIntents
import SwiftData

struct HabitEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Habit"
    static var defaultQuery = HabitQuery()

    var id: UUID
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct HabitQuery: EntityStringQuery {
    @MainActor
    private func all() -> [Habit] {
        let context = ModelContext(AppData.container)
        let habits = (try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        return habits.filter { !$0.archived }
    }

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [HabitEntity] {
        all().filter { identifiers.contains($0.id) }.map { HabitEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [HabitEntity] {
        all().filter { $0.name.localizedCaseInsensitiveContains(string) }.map { HabitEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func suggestedEntities() async throws -> [HabitEntity] {
        all().map { HabitEntity(id: $0.id, name: $0.name) }
    }
}

struct MarkHabitDoneIntent: AppIntent {
    static var title: LocalizedStringResource = "Mark habit done"
    static var description = IntentDescription("Marks a habit as done for today.")

    @Parameter(title: "Habit")
    var habit: HabitEntity

    static var parameterSummary: some ParameterSummary { Summary("Mark \(\.$habit) done") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ModelContext(AppData.container)
        let id = habit.id
        let all = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
        guard let h = all.first(where: { $0.id == id }) else {
            return .result(dialog: "I couldn't find that habit.")
        }
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let actions = HabitActions(context: context, engine: engine)
        let snap = h.snapshot(calendar: engine.calendar)
        let period = engine.periodStart(today, h.type)

        switch engine.status(snap, period: period, today: today) {
        case .met: return .result(dialog: "\(h.name) is already done.")
        case .exception: return .result(dialog: "\(h.name) is covered by an exception.")
        case .paused: return .result(dialog: "\(h.name) is paused.")
        default: break
        }
        let cur = actions.count(h, on: today)
        let next = (h.type == .daily && h.goal > 1) ? cur + 1 : max(cur, 1)
        actions.setCount(h, on: today, to: next)
        return .result(dialog: "Marked \(h.name) done.")
    }
}

struct MarkMinimumIntent: AppIntent {
    static var title: LocalizedStringResource = "Do the small version"
    static var description = IntentDescription("Marks the small version of a habit as done for today.")

    @Parameter(title: "Habit")
    var habit: HabitEntity

    static var parameterSummary: some ParameterSummary { Summary("Small version of \(\.$habit)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ModelContext(AppData.container)
        let id = habit.id
        guard let h = ((try? context.fetch(FetchDescriptor<Habit>())) ?? []).first(where: { $0.id == id }) else {
            return .result(dialog: "I couldn't find that habit.")
        }
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        HabitActions(context: context, engine: engine).setMinimal(h, on: engine.calendar.startOfDay(for: .now))
        return .result(dialog: "Small version of \(h.name) done. It counts.")
    }
}

struct SkipHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "Skip habit today"
    static var description = IntentDescription("Skips a habit today without breaking the streak.")

    @Parameter(title: "Habit")
    var habit: HabitEntity

    static var parameterSummary: some ParameterSummary { Summary("Skip \(\.$habit) today") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ModelContext(AppData.container)
        let id = habit.id
        guard let h = ((try? context.fetch(FetchDescriptor<Habit>())) ?? []).first(where: { $0.id == id }) else {
            return .result(dialog: "I couldn't find that habit.")
        }
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        HabitActions(context: context, engine: engine).setSkipped(h, on: engine.calendar.startOfDay(for: .now), skipped: true)
        return .result(dialog: "Skipped \(h.name) today. Your streak is safe.")
    }
}

/// Lets a Focus mode show only today's focus habits.
struct HabitsFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Habits focus"
    static var description: IntentDescription? = IntentDescription("Show only today's focus habits while this Focus is on.")

    @Parameter(title: "Only today's focus", default: false)
    var onlyFocus: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: onlyFocus ? "Focus habits only" : "All habits")
    }

    func perform() async throws -> some IntentResult {
        AppData.defaults.set(onlyFocus, forKey: "focusOnlyTop3")
        return .result()
    }
}

struct HabitsLeftIntent: AppIntent {
    static var title: LocalizedStringResource = "How many habits are left"
    static var description = IntentDescription("Tells you which habits are still open today.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ModelContext(AppData.container)
        let habits = (try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let open = habits.filter { h in
            guard !h.archived else { return false }
            let p = engine.periodStart(today, h.type)
            return engine.status(h.snapshot(calendar: engine.calendar), period: p, today: today) == .pending
        }
        if open.isEmpty { return .result(dialog: "Everything is done.") }
        let names = open.prefix(5).map(\.name).joined(separator: ", ")
        let more = open.count > 5 ? " and \(open.count - 5) more" : ""
        return .result(dialog: "\(open.count) left: \(names)\(more).")
    }
}

struct HabitsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: MarkHabitDoneIntent(),
                    phrases: ["Mark \(\.$habit) done in \(.applicationName)",
                              "Mark \(\.$habit) in \(.applicationName)"],
                    shortTitle: "Mark habit done", systemImageName: "checkmark.circle")
        AppShortcut(intent: MarkMinimumIntent(),
                    phrases: ["Small version of \(\.$habit) in \(.applicationName)"],
                    shortTitle: "Small version", systemImageName: "checkmark.circle.badge.questionmark")
        AppShortcut(intent: SkipHabitIntent(),
                    phrases: ["Skip \(\.$habit) in \(.applicationName)"],
                    shortTitle: "Skip habit", systemImageName: "forward")
        AppShortcut(intent: HabitsLeftIntent(),
                    phrases: ["How many habits are left in \(.applicationName)",
                              "What is left in \(.applicationName)"],
                    shortTitle: "Habits left", systemImageName: "list.bullet")
    }
}
