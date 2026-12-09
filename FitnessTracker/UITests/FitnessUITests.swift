import XCTest

final class FitnessUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-reset"]
        app.launch()
    }

    // helpers
    func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    func shot(_ name: String) { try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/ui-\(name).png")) }
    func relaunch() { app.terminate(); app.launchArguments = []; app.launch() }
    func wait(_ e: XCUIElement, _ t: TimeInterval = 5, _ msg: String = "") { XCTAssertTrue(e.waitForExistence(timeout: t), "missing: \(msg) \(e)") }
    func text(_ s: String) -> XCUIElement { app.staticTexts[s].firstMatch }
    func contains(_ s: String) -> XCUIElement { app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    func dismissKeyboard() {
        let done = app.buttons["Done"]
        if app.keyboards.count > 0 && done.exists && done.isHittable { done.tap() } else { app.swipeDown() }
    }
    func setField(_ id: String, _ v: String) {
        let f = el(id); wait(f, 5, id); f.tap()
        let cur = (f.value as? String) ?? ""
        f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: cur.count + 2) + v)
        dismissKeyboard()
    }
    func startPush() {
        el("tpl-Push").tap()
        wait(el("start"), 5, "start"); el("start").tap()
    }
    func toLift() {
        wait(el("finish")); XCTAssertEqual(el("finish").label, "Start Workout")
        el("finish").tap()
        wait(text("Push"), 5, "lift title"); XCTAssertEqual(el("finish").label, "Finish Workout")
    }

    func test01_templatesList() {
        for n in ["Push", "Pull", "Legs", "Upper Body", "Lower Body", "Stretch", "Yoga", "Calisthenics"] {
            wait(el("tpl-\(n)"), 3, n)
        }
        shot("01-templates")
    }

    func test02_workoutFlowResumeEditFinishUpdateTemplate() {
        startPush()
        // stretch step first
        wait(text("Stretch")); 
        XCTAssertFalse(contains("Rest 0:").exists)
        el("tick-s-0-0").tap()
        XCTAssertEqual(el("tick-s-0-0").label, "done")
        XCTAssertFalse(contains("Rest 0:").exists, "stretch tick must not start rest")
        shot("02-stretch")
        toLift()
        // edit value and tick
        setField("kg-l-0-0", "90")
        XCTAssertEqual(el("kg-l-0-0").value as? String, "90")
        el("tick-l-0-0").tap()
        XCTAssertEqual(el("tick-l-0-0").label, "done")
        wait(contains("Rest 0:"), 3, "rest text")
        shot("03-lift-ticked")
        // close and reopen
        relaunch()
        wait(el("finish"), 8, "resume")
        XCTAssertEqual(el("finish").label, "Finish Workout")
        XCTAssertEqual(el("tick-l-0-0").label, "done", "tick kept")
        XCTAssertEqual(el("kg-l-0-0").value as? String, "90", "value kept")
        shot("04-resumed")
        // add exercise
        el("add-lift-ex").tap()
        let squat = app.buttons["Barbell Back Squat"].firstMatch
        wait(squat, 5, "picker row"); squat.tap()
        wait(text("Barbell Back Squat"), 5, "added")
        // menu on first exercise: add note
        el("menu-0").tap()
        app.buttons["Add note"].tap()
        let tf = app.alerts.textFields.firstMatch; wait(tf); tf.typeText("felt heavy")
        app.alerts.buttons["Save"].tap()
        wait(text("felt heavy"), 3, "note")
        // move down
        el("menu-0").tap(); app.buttons["Move down"].tap()
        shot("05-edited")
        // remove last exercise (hanging leg raise) via menu index 6
        // finish -> ask to update
        el("finish").tap()
        let yes = app.buttons["Yes, update template"]
        wait(yes, 5, "update dialog"); shot("06-dialog"); yes.tap()
        wait(el("tpl-Push"), 8, "back to templates")
        el("tpl-Push").tap()
        wait(text("Barbell Back Squat"), 5, "template updated with new exercise")
        shot("07-template-updated")
    }

    func test03_noChangeNoDialogAndNoUpdate() {
        startPush(); toLift()
        el("tick-l-0-0").tap()
        el("finish").tap()
        XCTAssertFalse(app.buttons["Yes, update template"].waitForExistence(timeout: 2), "no dialog when nothing changed")
        wait(el("tpl-Push"), 8, "back")
    }

    func test04_noKeepsTemplate() {
        startPush(); toLift()
        setField("reps-l-1-0", "12")
        el("tick-l-1-0").tap()
        el("finish").tap()
        let no = app.buttons["No, keep template"]
        wait(no, 5, "dialog"); no.tap()
        wait(el("tpl-Push"), 8)
        el("tpl-Push").tap()
        wait(text("Incline Dumbbell Press"))
        XCTAssertTrue(contains("3 × 8 @ 30 kg").exists, "template unchanged")
    }

    func test05_historyStatsStreak() {
        startPush(); toLift()
        el("tick-l-0-0").tap(); el("finish").tap()
        wait(el("tpl-Push"), 8)
        XCTAssertTrue(app.tabBars.buttons["History"].exists)
        app.tabBars.buttons["History"].tap()
        shot("08-history")
        let day = String(Calendar.current.component(.day, from: Date()))
        let cell = app.buttons[day].firstMatch
        wait(cell, 5, "today cell")
        cell.tap()
        wait(app.navigationBars["Push"], 5, "workout detail")
        shot("09-detail")
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Stats"].tap()
        shot("10-stats")
        wait(text("Best 1"), 3, "streak best")
        app.tabBars.buttons["Templates"].tap()
        XCTAssertEqual(el("flame").label.isEmpty, false)
    }

    func test06_twoWorkoutsSameDayCountOnce() {
        for _ in 0..<2 {
            el("tpl-Stretch").tap(); wait(el("start")); el("start").tap()
            wait(el("finish")); el("tick-l-0-0").tap(); el("finish").tap()
            wait(el("tpl-Stretch"), 8)
        }
        app.tabBars.buttons["Stats"].tap()
        shot("11-stats-two")
        wait(text("1"), 3)
        XCTAssertTrue(app.staticTexts["Workouts · \(DateFormatter().shortMonthSymbols[Calendar.current.component(.month, from: Date()) - 1])"].exists)
    }

    func test07_newTemplateEditDeleteReorder() {
        el("new-template").tap()
        el("edit-template").tap()
        let name = app.textFields["Name"]; wait(name, 3, "name field")
        name.tap(); name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 15) + "Arms")
        el("add-ex").tap()
        let row = app.buttons["Cable Lateral Raise"].firstMatch; wait(row, 5, "pick"); row.tap()
        shot("12-newtpl")
        el("edit-template").tap()
        app.navigationBars.buttons.firstMatch.tap()
        wait(el("tpl-Arms"), 3, "new template in list")
        // delete via edit mode
        el("list-edit").tap()
        shot("13-list-edit")
        let del = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete'")).firstMatch
        wait(del, 3, "delete handle")
        let reorder = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).firstMatch
        XCTAssertTrue(reorder.exists, "reorder handle")
        del.tap()
        let confirm = app.buttons["Delete"].firstMatch
        wait(confirm, 3); shot("14-delete-confirm")
    }

    func test08_settingsRestToggleOff() {
        el("settings").tap()
        let rest = app.switches.firstMatch; wait(rest, 3, "switch")
        shot("15-settings")
        XCTAssertTrue(app.staticTexts["Back up"].exists || app.buttons["Back up"].exists || contains("Back up").exists)
        app.switches["Rest timer  1 min"].firstMatch.tap()
        app.buttons["Done"].tap()
        startPush(); toLift()
        el("tick-l-0-0").tap()
        XCTAssertFalse(contains("Rest 0:").waitForExistence(timeout: 2), "no rest when off")
    }

    func test09_cancelWorkout() {
        startPush(); toLift()
        app.buttons["Cancel workout"].tap()
        app.buttons["Cancel workout"].firstMatch.tap()
        wait(el("tpl-Push"), 5)
        XCTAssertFalse(el("finish").exists)
    }
}
