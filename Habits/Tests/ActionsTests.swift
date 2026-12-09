import XCTest
import SwiftData

@MainActor
final class ActionsTests: XCTestCase {
    var container: ModelContainer!
    var context: ModelContext!
    var engine: HabitEngine!
    var today: Date!

    override func setUp() async throws {
        let schema = Schema([Habit.self, CheckIn.self, ExceptionMark.self, Pause.self])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        context = container.mainContext
        engine = HabitEngine.make(weekStart: 2)
        today = engine.calendar.startOfDay(for: .now)
    }

    func makeHabit(_ type: HabitType = .daily, goal: Int = 1) -> Habit {
        let h = Habit(name: "Test", type: type, goal: goal, createdAt: engine.calendar.date(byAdding: .day, value: -30, to: today)!)
        context.insert(h)
        return h
    }

    func testTapTurnsOnThenOffAndUndoRestores() {
        let h = makeHabit()
        let a = HabitActions(context: context, engine: engine)
        let r1 = a.tap(h, on: today)
        XCTAssertEqual(r1.previous, 0); XCTAssertEqual(r1.new, 1)
        XCTAssertEqual(engine.status(h.snapshot(calendar: engine.calendar), period: today, today: today), .met)

        a.setCount(h, on: today, to: r1.previous)   // undo
        XCTAssertEqual(engine.status(h.snapshot(calendar: engine.calendar), period: today, today: today), .pending)
        XCTAssertTrue(h.liveCheckIns.isEmpty)
    }

    func testCountHabitGoesUpThenResets() {
        let h = makeHabit(.daily, goal: 3)
        let a = HabitActions(context: context, engine: engine)
        XCTAssertEqual(a.tap(h, on: today).new, 1)
        XCTAssertEqual(a.tap(h, on: today).new, 2)
        XCTAssertEqual(a.tap(h, on: today).new, 3)
        XCTAssertEqual(a.tap(h, on: today).new, 0)
    }

    func testDayCompleteAfterLastTick() {
        let h1 = makeHabit(); let h2 = makeHabit()
        let a = HabitActions(context: context, engine: engine)
        a.tap(h1, on: today)
        var snaps = [h1, h2].map { $0.snapshot(calendar: engine.calendar) }
        XCTAssertFalse(engine.isDayComplete(snaps, day: today, today: today))
        a.tap(h2, on: today)
        snaps = [h1, h2].map { $0.snapshot(calendar: engine.calendar) }
        XCTAssertTrue(engine.isDayComplete(snaps, day: today, today: today))
    }

    func testWeeklyTickCountsForWholeWeek() {
        let h = makeHabit(.weekly, goal: 1)
        HabitActions(context: context, engine: engine).tap(h, on: today)
        let p = engine.periodStart(today, .weekly)
        XCTAssertEqual(engine.status(h.snapshot(calendar: engine.calendar), period: p, today: today), .met)
    }

    func testExceptionIsStoredAndRemoved() {
        let h = makeHabit()
        let a = HabitActions(context: context, engine: engine)
        let plan = engine.exceptionPlan(h.snapshot(calendar: engine.calendar), from: today, to: today)
        XCTAssertTrue(plan.allowed)
        a.addExceptions(h, periods: plan.periods)
        XCTAssertEqual(h.exceptions.count, 1)
        XCTAssertEqual(engine.status(h.snapshot(calendar: engine.calendar), period: today, today: today), .exception)
        a.removeException(h.exceptions[0])
        XCTAssertTrue(h.liveExceptions.isEmpty)
    }

    func testPauseAndResume() {
        let h = makeHabit()
        let a = HabitActions(context: context, engine: engine)
        a.pause(h, from: today, until: nil)
        XCTAssertTrue(engine.isPaused(h.snapshot(calendar: engine.calendar), on: today))
        a.resume(h, today: today)
        XCTAssertFalse(engine.isPaused(h.snapshot(calendar: engine.calendar), on: today))
    }

    func testDeleteRemovesHistory() throws {
        let h = makeHabit()
        let a = HabitActions(context: context, engine: engine)
        a.tap(h, on: today)
        a.delete(h)
        XCTAssertEqual(try context.fetch(FetchDescriptor<CheckIn>()).count, 0)
    }
}
