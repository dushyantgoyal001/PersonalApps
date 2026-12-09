import SwiftUI
import SwiftData
import WidgetKit
import UserNotifications

@main
struct HabitsApp: App {
    let container: ModelContainer
    @AppStorage("appLock") private var appLock = false
    @State private var locked = UserDefaults.standard.bool(forKey: "appLock")
    @Environment(\.scenePhase) private var scenePhase

    init() {
        container = AppData.container
        NotificationScheduler.registerCategories()
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
        #if DEBUG
        if CommandLine.arguments.contains("-demo") { Self.seedDemo(container.mainContext) }
        if let names = UserDefaults.standard.string(forKey: "removeHabits") {
            let ctx = container.mainContext
            let wanted = Set(names.components(separatedBy: "|"))
            let all = (try? ctx.fetch(FetchDescriptor<Habit>())) ?? []
            for h in all where wanted.contains(h.name) {
                SyncTombstones.record(h.id)
                ctx.delete(h)
                print("Removed habit: \(h.name)")
            }
            try? ctx.save()
        }
        if CommandLine.arguments.contains("-importHabitShare"),
           let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
           let text = try? String(contentsOf: docs.appending(path: "HabitShareData.csv"), encoding: .utf8) {
            let r = HabitShareImport.run(csv: text, into: container.mainContext)
            print("HabitShare import: \(r.ticks) ticks, \(r.crosses) crosses, \(r.habitsAdded) new habits")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                if locked && appLock {
                    LockOverlay { locked = false }
                        .transition(.opacity)
                }
            }
            .preferredColorScheme(.dark)
            .background(Theme.bg)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background && appLock { locked = true }
                if phase == .background { WidgetCenter.shared.reloadAllTimelines() }
                if phase == .active { NotificationScheduler.rebuild(container.mainContext) }
                if phase != .active || SyncService.isEnabled { SyncService.sync(container.mainContext) }
            }
        }
        .modelContainer(container)
    }

    #if DEBUG
    /// Sample data for screenshots. Only used when launched with -demo.
    @MainActor
    static func seedDemo(_ context: ModelContext) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        func day(_ back: Int) -> Date { cal.date(byAdding: .day, value: -back, to: today)! }
        let created = day(120)

        func make(_ name: String, _ type: HabitType, goal: Int = 1, order: Int) -> Habit {
            let h = Habit(name: name, type: type, goal: goal, sortOrder: order, createdAt: created)
            context.insert(h)
            return h
        }
        func tick(_ h: Habit, _ back: Int) {
            let ci = CheckIn(date: day(back), count: h.goal)
            context.insert(ci)
            ci.habit = h
        }
        func except(_ h: Habit, _ back: Int) {
            let e = ExceptionMark(date: day(back))
            context.insert(e)
            e.habit = h
        }

        let water = make("Drink water", .daily, order: 0)
        for b in 0...12 { tick(water, b) }
        let read = make("Read 20 min", .daily, order: 1)
        for b in 1...4 { tick(read, b) }
        except(read, 5); except(read, 6)
        for b in 7...20 { tick(read, b) }
        let meditate = make("Meditate", .daily, order: 2)
        tick(meditate, 1); tick(meditate, 2)

        let parents = make("Call parents", .weekly, order: 0)
        for w in 0..<8 { tick(parents, w * 7 + 1) }
        let workout = make("Workout", .weekly, goal: 3, order: 1)
        tick(workout, 1); tick(workout, 2)
        for w in 1..<4 { for k in 0..<3 { tick(workout, w * 7 + k + 1) } }

        let budget = make("Review budget", .monthly, order: 0)
        tick(budget, 35); tick(budget, 65)

        try? context.save()
    }
    #endif
}
