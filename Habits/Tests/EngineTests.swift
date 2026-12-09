import XCTest

final class EngineTests: XCTestCase {
    var cal: Calendar!
    var engine: HabitEngine!

    override func setUp() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        cal = c
        engine = HabitEngine(calendar: c)
    }

    func d(_ y: Int, _ m: Int, _ day: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day))!
    }

    func snap(_ type: HabitType = .daily, goal: Int = 1, created: Date? = nil, maxEx: Int = 2,
              checkIns: [Date: Int] = [:], exceptions: Set<Date> = [], pauses: [PauseSpan] = []) -> HabitSnapshot {
        HabitSnapshot(type: type, goal: goal, createdAt: created ?? d(2026, 1, 1), maxExceptionsPerMonth: maxEx,
                      checkIns: checkIns, exceptions: exceptions, pauses: pauses)
    }

    // 2026-11-28 is a Saturday.
    let today = Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 11, day: 28))!

    func testDailyStreakCountsDaysInARow() {
        let s = snap(checkIns: [d(2026, 11, 28): 1, d(2026, 11, 27): 1, d(2026, 11, 26): 1])
        let r = engine.streak(s, today: today)
        XCTAssertEqual(r.current, 3)
        XCTAssertFalse(r.isIce)
    }

    func testTodayNotDoneYetDoesNotBreakStreak() {
        let s = snap(checkIns: [d(2026, 11, 27): 1, d(2026, 11, 26): 1])
        XCTAssertEqual(engine.streak(s, today: today).current, 2)
    }

    func testMissedDayBreaksStreak() {
        let s = snap(checkIns: [d(2026, 11, 28): 1, d(2026, 11, 26): 1, d(2026, 11, 25): 1])
        XCTAssertEqual(engine.streak(s, today: today).current, 1)
        XCTAssertEqual(engine.streak(s, today: today).best, 2)
    }

    func testExceptionKeepsStreakAndTurnsFlameBlue() {
        let s = snap(checkIns: [d(2026, 11, 22): 1, d(2026, 11, 21): 1],
                     exceptions: [d(2026, 11, 25), d(2026, 11, 26), d(2026, 11, 27)])
        let r = engine.streak(s, today: today) // 28 pending, 25-27 exceptions, 22 & 21 done, 23-24 missed?
        // 24 and 23 are missed, so the streak stops there.
        XCTAssertEqual(r.current, 0)

        let s2 = snap(checkIns: [d(2026, 11, 24): 1, d(2026, 11, 23): 1],
                      exceptions: [d(2026, 11, 25), d(2026, 11, 26), d(2026, 11, 27)])
        let r2 = engine.streak(s2, today: today)
        XCTAssertEqual(r2.current, 2)
        XCTAssertTrue(r2.isIce)
    }

    func testFlameTurnsOrangeAfterNormalDay() {
        let s = snap(checkIns: [d(2026, 11, 28): 1, d(2026, 11, 24): 1],
                     exceptions: [d(2026, 11, 25), d(2026, 11, 26), d(2026, 11, 27)])
        let r = engine.streak(s, today: today)
        XCTAssertEqual(r.current, 2)
        XCTAssertFalse(r.isIce)
    }

    func testWeeklyStreakCountsWeeks() {
        // Weeks start Monday. Goal 2 per week.
        let s = snap(.weekly, goal: 2, checkIns: [
            d(2026, 11, 24): 1, d(2026, 11, 26): 1,   // this week (Mon 23 - Sun 29): met
            d(2026, 11, 17): 1, d(2026, 11, 19): 1,   // last week: met
            d(2026, 11, 10): 1                        // week before: only 1 -> missed
        ])
        let r = engine.streak(s, today: today)
        XCTAssertEqual(r.current, 2)
    }

    func testWeeklyCurrentWeekPendingDoesNotBreak() {
        let s = snap(.weekly, goal: 3, checkIns: [
            d(2026, 11, 17): 1, d(2026, 11, 18): 1, d(2026, 11, 19): 1
        ])
        XCTAssertEqual(engine.streak(s, today: today).current, 1)
    }

    func testMonthlyStreak() {
        let s = snap(.monthly, created: d(2026, 8, 5), checkIns: [d(2026, 9, 10): 1, d(2026, 10, 3): 1, d(2026, 11, 1): 1])
        XCTAssertEqual(engine.streak(s, today: today).current, 3)
    }

    func testPauseKeepsStreak() {
        let s = snap(checkIns: [d(2026, 11, 14): 1, d(2026, 11, 13): 1],
                     pauses: [PauseSpan(start: d(2026, 11, 15), end: nil)])
        let r = engine.streak(s, today: today)
        XCTAssertEqual(r.current, 2)
        XCTAssertFalse(r.isIce)
    }

    func testDayCompleteNeedsAllDailyHabits() {
        let a = snap(checkIns: [d(2026, 11, 27): 1])
        let b = snap(exceptions: [d(2026, 11, 27)])
        let c = snap(.weekly, goal: 3) // must not block
        XCTAssertTrue(engine.isDayComplete([a, b, c], day: d(2026, 11, 27), today: today))

        let missing = snap()
        XCTAssertFalse(engine.isDayComplete([a, missing], day: d(2026, 11, 27), today: today))
        XCTAssertFalse(engine.isDayComplete([], day: d(2026, 11, 27), today: today))
    }

    func testDayCompleteSkipsPausedHabit() {
        let a = snap(checkIns: [d(2026, 11, 27): 1])
        let paused = snap(pauses: [PauseSpan(start: d(2026, 11, 20), end: nil)])
        XCTAssertTrue(engine.isDayComplete([a, paused], day: d(2026, 11, 27), today: today))
    }

    func testExceptionPlanStaysInsideLimit() {
        let s = snap(maxEx: 3)
        let ok = engine.exceptionPlan(s, from: d(2026, 11, 23), to: d(2026, 11, 25))
        XCTAssertEqual(ok.periods.count, 3)
        XCTAssertEqual(ok.left, 0)
        XCTAssertTrue(ok.allowed)

        let tooMany = engine.exceptionPlan(s, from: d(2026, 11, 23), to: d(2026, 11, 26))
        XCTAssertEqual(tooMany.left, -1)
        XCTAssertFalse(tooMany.allowed)
    }

    func testExceptionPlanCountsExistingAndSkipsDoneDays() {
        let s = snap(maxEx: 3, checkIns: [d(2026, 11, 24): 1], exceptions: [d(2026, 11, 20)])
        let plan = engine.exceptionPlan(s, from: d(2026, 11, 23), to: d(2026, 11, 25))
        XCTAssertEqual(plan.periods.count, 2)      // 24th is already done
        XCTAssertEqual(plan.left, 0)               // 3 max - 1 used - 2 new
    }

    func testWeeklyExceptionCoversWholeWeek() {
        let s = snap(.weekly, goal: 3, maxEx: 1)
        let plan = engine.exceptionPlan(s, from: d(2026, 11, 24), to: d(2026, 11, 26))
        XCTAssertEqual(plan.periods, [d(2026, 11, 23)])
        XCTAssertTrue(plan.allowed)
    }

    func testExceptionLimitZeroMeansNone() {
        let s = snap(maxEx: 0)
        XCTAssertFalse(engine.exceptionPlan(s, from: d(2026, 11, 28), to: d(2026, 11, 28)).allowed)
    }

    func testStatusBeforeCreationIsNotStarted() {
        let s = snap(created: d(2026, 11, 20))
        XCTAssertEqual(engine.status(s, period: d(2026, 11, 10), today: today), .notStarted)
    }

    func testCountGoalNeedsAllTicks() {
        let s = snap(goal: 3, checkIns: [d(2026, 11, 28): 2])
        XCTAssertEqual(engine.status(s, period: d(2026, 11, 28), today: today), .pending)
        let s2 = snap(goal: 3, checkIns: [d(2026, 11, 28): 3])
        XCTAssertEqual(engine.status(s2, period: d(2026, 11, 28), today: today), .met)
    }
}

final class AttendanceTests: XCTestCase {
    var cal: Calendar!
    var engine: HabitEngine!
    override func setUp() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2
        cal = c
        engine = HabitEngine(calendar: c)
    }
    func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }
    var today: Date { d(2026, 11, 28) }

    func snap(created: Date, checkIns: [Date: Int], exceptions: Set<Date> = []) -> HabitSnapshot {
        HabitSnapshot(type: .daily, goal: 1, createdAt: created, maxExceptionsPerMonth: 2,
                      checkIns: checkIns, exceptions: exceptions, pauses: [])
    }

    func testNothingDueIsNil() {
        XCTAssertNil(engine.attendance(snap(created: today, checkIns: [:]), today: today))
    }

    func testAttendancePercent() {
        // Created 10 days ago (18 Nov). Past days 18...27 = 10 due. 8 done.
        var ci: [Date: Int] = [:]
        for day in 18...25 { ci[d(2026, 11, day)] = 1 }
        let a = engine.attendance(snap(created: d(2026, 11, 18), checkIns: ci), today: today)
        XCTAssertEqual(a, Attendance(percent: 80, done: 8, due: 10))
    }

    func testTodayDoneCountsButTodayOpenDoesNot() {
        let open = engine.attendance(snap(created: d(2026, 11, 26), checkIns: [d(2026, 11, 26): 1, d(2026, 11, 27): 1]), today: today)
        XCTAssertEqual(open?.percent, 100)
        XCTAssertEqual(open?.due, 2)
        let done = engine.attendance(snap(created: d(2026, 11, 26), checkIns: [d(2026, 11, 26): 1, d(2026, 11, 27): 1, d(2026, 11, 28): 1]), today: today)
        XCTAssertEqual(done?.due, 3)
    }

    func testExceptionsAreLeftOut() {
        let a = engine.attendance(snap(created: d(2026, 11, 24), checkIns: [d(2026, 11, 24): 1, d(2026, 11, 25): 1],
                                       exceptions: [d(2026, 11, 26), d(2026, 11, 27)]), today: today)
        XCTAssertEqual(a, Attendance(percent: 100, done: 2, due: 2))
    }

    func testCompleteDaysInMonth() {
        let a = snap(created: d(2026, 11, 1), checkIns: [d(2026, 11, 2): 1, d(2026, 11, 3): 1, d(2026, 11, 5): 1])
        let days = engine.completeDays([a], inMonthOf: d(2026, 11, 10), today: today)
        XCTAssertEqual(days, [d(2026, 11, 2), d(2026, 11, 3), d(2026, 11, 5)])
    }

    // MARK: Cross, skip, weekly view

    func testSkippedDayDoesNotBreakStreak() {
        var s = snap(created: d(2026, 1, 1), checkIns: [d(2026, 11, 28): 1, d(2026, 11, 26): 1, d(2026, 11, 25): 1])
        s.skipped = [d(2026, 11, 27)]
        XCTAssertEqual(engine.streak(s, today: today).current, 3)
    }

    func testCrossedDayBreaksStreak() {
        var s = snap(created: d(2026, 1, 1), checkIns: [d(2026, 11, 28): 1, d(2026, 11, 26): 1])
        s.crossed = [d(2026, 11, 27)]
        XCTAssertEqual(engine.streak(s, today: today).current, 1)
        XCTAssertEqual(engine.status(s, period: d(2026, 11, 27), today: today), .missed)
    }

    func testCrossedTodayIsMissedNotPending() {
        var s = snap(created: d(2026, 1, 1), checkIns: [:])
        s.crossed = [today]
        XCTAssertEqual(engine.status(s, period: today, today: today), .missed)
    }

    func testWeekProgressCountsDoneDaysThisWeek() {
        // Week starts Monday 2026-11-23. Done Mon, Tue, Sat.
        let s = snap(created: d(2026, 1, 1), checkIns: [d(2026, 11, 23): 1, d(2026, 11, 24): 1, d(2026, 11, 28): 1])
        let w = engine.weekProgress(s, containing: today, today: today)
        XCTAssertEqual(w.done, 3)
        XCTAssertEqual(w.total, 7)
    }

    func testGoalProgress() {
        let s = snap(created: d(2026, 1, 1), checkIns: [d(2026, 11, 27): 1, d(2026, 11, 28): 1])
        XCTAssertEqual(engine.goalProgress(s, totalGoal: 10)?.done, 2)
        XCTAssertNil(engine.goalProgress(s, totalGoal: 0))
    }
}
