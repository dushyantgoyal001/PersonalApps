import Foundation
import SwiftUI
import Observation
import AVFoundation
import UIKit
import UserNotifications
import ActivityKit
import WidgetKit

enum Sec { case lift, stretch }

struct PendingTemplate {
    struct Change: Identifiable { let id = UUID(); let name: String; let was: String; let now: String }
    let templateID: String
    let name: String
    let exercises: [TemplateEx]
    let changes: [Change]
}

@Observable
@MainActor
final class Store {
    var templates: [Template] = []
    var workouts: [Workout] = []
    var weights: [BodyWeight] = []
    var measurements: [Measurement] = []
    var goals: [ExerciseGoal] = []
    var pendingTemplate: PendingTemplate?
    private var activity: Activity<RestAttributes>?
    var active: ActiveWorkout?
    var restEnd: Date?
    var showDone = false
    var toastText: String?
    var toastGood = false

    var restOn: Bool { didSet { UserDefaults.standard.set(restOn, forKey: "ft-rest") } }
    var hapticsOn: Bool { didSet { UserDefaults.standard.set(hapticsOn, forKey: "ft-haptics") } }
    var syncFolderName: String? = nil
    var lastBackup: Date? { didSet { UserDefaults.standard.set(lastBackup, forKey: "ft-backup") } }

    private var restTask: Task<Void, Never>?
    private var player: AVAudioPlayer?
    let fileURL: URL

    init() {
        let d = UserDefaults.standard
        defer {
            if CommandLine.arguments.contains("-import-strong"),
               let t = try? String(contentsOf: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("strong_workouts.csv"), encoding: .utf8) {
                importCSV(t)
            }
        }
        if CommandLine.arguments.contains("-reset") {
            for k in ["ft-rest", "ft-haptics", "ft-backup", "ft-active", "ft-sync-bookmark"] { d.removeObject(forKey: k) }
            try? FileManager.default.removeItem(at: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("fitness.json"))
        }
        restOn = d.object(forKey: "ft-rest") as? Bool ?? true
        hapticsOn = d.object(forKey: "ft-haptics") as? Bool ?? true
        lastBackup = d.object(forKey: "ft-backup") as? Date
        fileURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("fitness.json")
        load()
        if let data = d.data(forKey: "ft-active"), let a = try? JSONDecoder().decode(ActiveWorkout.self, from: data) { active = a }
        syncFolderName = Sync.folderName
    }

    // MARK: storage
    func load() {
        if let data = try? Data(contentsOf: fileURL), let s = try? Self.decoder.decode(Snapshot.self, from: data) {
            templates = s.templates; workouts = s.workouts; weights = s.weights; measurements = s.measurements ?? []; goals = s.goals ?? []
        }
        if templates.isEmpty { templates = Seed.templates(); save() }
        if !weights.isEmpty {
            for w in weights { measurements.append(Measurement(kind: "Weight", date: w.date, value: w.kg)) }
            weights = []; save()
        }
    }

    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
    static var encoder: JSONEncoder {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }

    var snapshot: Snapshot { Snapshot(templates: templates, workouts: workouts, weights: weights, measurements: measurements, goals: goals) }

    func save() {
        if let data = try? Self.encoder.encode(snapshot) { try? data.write(to: fileURL, options: .atomic) }
        publishSummary()
    }

    func publishSummary() {
        let s = streak()
        var sum = WidgetSummary(streak: s.current, best: s.best, month: count(inMonthOffset: 0))
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let days = workoutDays()
        let monday = cal.date(byAdding: .day, value: cal.firstWeekday == 1 ? 1 : 0, to: start)!
        for i in 0..<5 { sum.week[i] = days.contains(cal.date(byAdding: .day, value: i, to: monday)!) }
        if let l = workouts.max(by: { $0.start < $1.start }) { sum.lastName = l.name; sum.lastDate = l.start }
        sum.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func saveActive() {
        if let a = active, let data = try? JSONEncoder().encode(a) {
            UserDefaults.standard.set(data, forKey: "ft-active")
        } else {
            UserDefaults.standard.removeObject(forKey: "ft-active")
        }
    }

    // MARK: templates
    var visibleTemplates: [Template] {
        templates.filter { !$0.hidden && !$0.deleted }.sorted { $0.order < $1.order }
    }
    func template(_ id: String) -> Template? { templates.first { $0.id == id } }

    func update(_ t: Template) {
        guard let i = templates.firstIndex(where: { $0.id == t.id }) else { return }
        var n = t; n.updatedAt = Date()
        templates[i] = n
        save()
    }

    func newTemplate() -> String {
        let id = UUID().uuidString
        let order = (templates.map(\.order).max() ?? 0) + 1
        templates.append(Template(id: id, name: "New template", exercises: [], custom: true, order: order))
        save()
        return id
    }

    func moveTemplates(from: IndexSet, to: Int) {
        var list = visibleTemplates
        list.move(fromOffsets: from, toOffset: to)
        for (i, t) in list.enumerated() {
            if let j = templates.firstIndex(where: { $0.id == t.id }) { templates[j].order = i; templates[j].updatedAt = Date() }
        }
        save()
    }

    func deleteTemplate(_ id: String) {
        guard let i = templates.firstIndex(where: { $0.id == id }) else { return }
        templates[i].deleted = true; templates[i].updatedAt = Date(); save()
    }

    var allExerciseNames: [String] {
        Array(Set(templates.flatMap { $0.exercises.map(\.name) })).sorted()
    }

    // MARK: history helpers
    /// What you did the last time. Uses the newest workout that has this exercise,
    /// even if you did not tick every set (ticked sets only, when there are any).
    func lastSets(for name: String) -> [LoggedSet]? {
        for w in workouts.sorted(by: { $0.start > $1.start }) {
            if let e = (w.lift + w.stretch).first(where: { $0.name == name }), !e.sets.isEmpty {
                let done = e.sets.filter(\.done)
                return done.isEmpty ? e.sets : done
            }
        }
        return nil
    }

    func bestSet(for name: String) -> LoggedSet? {
        workouts.flatMap { $0.lift }.filter { $0.name == name }.flatMap(\.sets).filter(\.done)
            .max { ($0.kg, $0.reps) < ($1.kg, $1.reps) }
    }

    // MARK: start / run workout
    func block(_ ex: TemplateEx, lift: Bool) -> LoggedEx {
        // Start from the template, one entry per set. Past results show in the LAST column.
        let sets = ex.setPlans.map { LoggedSet(kg: $0.kg, reps: $0.reps) }
        return LoggedEx(name: ex.name, timed: ex.timed, sets: sets)
    }

    func startWorkout(_ id: String) {
        guard let t = template(id) else { return }
        let stretch = t.stretchID.flatMap { template($0) }
        var a = ActiveWorkout(
            templateID: id, name: t.name, start: Date(),
            phase: stretch != nil ? "stretch" : "lift",
            lift: t.exercises.map { block($0, lift: true) },
            stretch: (stretch?.exercises ?? []).map { block($0, lift: false) })
        a.initialLift = a.lift
        active = a
        saveActive()
        buzz(.medium)
    }

    func finishStretching() { active?.phase = "lift"; saveActive(); buzz(.medium) }

    // MARK: change the workout while it runs
    func templateEx(for name: String) -> TemplateEx {
        templates.flatMap(\.exercises).first { $0.name == name } ?? TemplateEx(name: name, sets: 3, reps: 10, kg: 0)
    }
    func addExercise(_ name: String) {
        guard active != nil else { return }
        active!.lift.append(block(templateEx(for: name), lift: true)); saveActive()
    }
    func removeExercise(_ i: Int) {
        guard active != nil, i < active!.lift.count else { return }
        active!.lift.remove(at: i); saveActive()
    }
    func moveExercise(_ i: Int, _ d: Int) {
        guard active != nil else { return }
        let j = i + d
        guard i >= 0, j >= 0, i < active!.lift.count, j < active!.lift.count else { return }
        active!.lift.swapAt(i, j); saveActive()
    }
    func swapExercise(_ i: Int, to name: String) {
        guard active != nil, i < active!.lift.count else { return }
        var t = templateEx(for: name)
        t.sets = active!.lift[i].sets.count
        active!.lift[i] = block(t, lift: true); saveActive()
    }
    func setNote(_ i: Int, _ text: String) {
        guard active != nil, i < active!.lift.count else { return }
        active!.lift[i].note = text.isEmpty ? nil : text; saveActive()
    }

    /// What the template would look like if it followed this workout.
    func templateFromWorkout(_ a: ActiveWorkout) -> [TemplateEx] {
        a.lift.map { e in
            var t = TemplateEx(name: e.name, sets: 1, reps: 10, kg: 0, timed: e.timed)
            t.setPlans = e.sets.map { SetPlan(kg: $0.kg, reps: $0.reps) }
            return t
        }
    }
    func differsFromTemplate(_ a: ActiveWorkout) -> Bool {
        guard let t = template(a.templateID) else { return false }
        if let start = a.initialLift {
            if start.count != a.lift.count { return true }
            return zip(start, a.lift).contains { x, y in
                x.name != y.name || x.sets.count != y.sets.count ||
                zip(x.sets, y.sets).contains { $0.kg != $1.kg || $0.reps != $1.reps }
            }
        }
        let n = templateFromWorkout(a)
        if n.count != t.exercises.count { return true }
        return zip(n, t.exercises).contains { $0.name != $1.name || $0.setPlans != $1.setPlans }
    }

    /// Saves the workout first. If you changed it, the "update template?" screen comes next.
    func requestFinish() {
        guard let a = active else { return }
        var pending: PendingTemplate?
        if differsFromTemplate(a), let t = template(a.templateID) {
            let new = templateFromWorkout(a)
            func line(_ p: [SetPlan], timed: Bool) -> String {
                p.map { timed ? "\($0.reps)s" : "\(fmtKg($0.kg)) × \($0.reps)" }.joined(separator: "   ")
            }
            var lines: [PendingTemplate.Change] = []
            for n in new {
                if let o = t.exercises.first(where: { $0.name == n.name }) {
                    if o.setPlans != n.setPlans { lines.append(.init(name: n.name, was: line(o.setPlans, timed: o.timed), now: line(n.setPlans, timed: n.timed))) }
                } else { lines.append(.init(name: n.name, was: "not in template", now: line(n.setPlans, timed: n.timed))) }
            }
            for o in t.exercises where !new.contains(where: { $0.name == o.name }) {
                lines.append(.init(name: o.name, was: line(o.setPlans, timed: o.timed), now: "removed"))
            }
            pending = PendingTemplate(templateID: t.id, name: t.name, exercises: new, changes: lines)
        }
        finish(updateTemplate: false)
        pendingTemplate = pending
    }

    func applyPendingTemplate(_ yes: Bool) {
        defer { pendingTemplate = nil }
        guard yes, let p = pendingTemplate, var t = template(p.templateID) else { return }
        let old = t.exercises
        t.exercises = p.exercises.map { n in
            var x = n; x.id = old.first { $0.name == n.name }?.id ?? n.id; return x
        }
        update(t)
    }

    func finish(updateTemplate: Bool) {
        guard let a = active else { return }
        if updateTemplate, var t = template(a.templateID) {
            let old = t.exercises
            t.exercises = templateFromWorkout(a).map { n in
                var x = n; x.id = old.first { $0.name == n.name }?.id ?? n.id; return x
            }
            update(t)
        }
        endRest()

        let w = Workout(templateID: a.templateID, name: a.name, start: a.start, end: a.start.addingTimeInterval(a.elapsed()), lift: a.lift, stretch: a.stretch)
        workouts.append(w)
        active = nil
        saveActive(); save()
        showDone = true
        notify(.success)
        Task {
            try? await Task.sleep(nanoseconds: 180_000_000); buzz(.medium)
            try? await Task.sleep(nanoseconds: 180_000_000); buzz(.heavy)
        }
        Sync.run(self)
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); showDone = false }
    }

    func cancelWorkout() { active = nil; endRest(); saveActive() }

    func endRest() {
        restEnd = nil; restTask?.cancel()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest"])
        let act = activity; activity = nil
        Task { await act?.end(nil, dismissalPolicy: .immediate) }
    }

    func setBinding(_ sec: Sec, _ e: Int, _ s: Int) -> Binding<LoggedSet> {
        Binding(
            get: {
                let list = sec == .lift ? self.active?.lift : self.active?.stretch
                guard let list, e < list.count, s < list[e].sets.count else { return LoggedSet(kg: 0, reps: 0) }
                return list[e].sets[s]
            },
            set: { v in
                guard self.active != nil else { return }
                if sec == .lift, e < self.active!.lift.count, s < self.active!.lift[e].sets.count { self.active!.lift[e].sets[s] = v }
                if sec == .stretch, e < self.active!.stretch.count, s < self.active!.stretch[e].sets.count { self.active!.stretch[e].sets[s] = v }
                self.saveActive()
            })
    }

    func addSet(_ sec: Sec, _ e: Int) {
        guard active != nil else { return }
        if sec == .lift { let l = active!.lift[e].sets.last ?? LoggedSet(kg: 0, reps: 0); active!.lift[e].sets.append(LoggedSet(kg: l.kg, reps: l.reps)) }
        else { let l = active!.stretch[e].sets.last ?? LoggedSet(kg: 0, reps: 0); active!.stretch[e].sets.append(LoggedSet(kg: l.kg, reps: l.reps)) }
        saveActive()
    }

    func toggle(_ sec: Sec, _ e: Int, _ s: Int) {
        guard active != nil else { return }
        var set = setBinding(sec, e, s).wrappedValue
        set.done.toggle()
        if set.done {
            notify(.success)
            if sec == .lift {
                let name = active!.lift[e].name
                if let best = bestSet(for: name), set.kg > best.kg || (set.kg == best.kg && set.reps > best.reps) {
                    set.pr = true
                    toast("New PR", good: true)
                } else { set.pr = false }
                if let g = goal(for: name), set.kg >= g.kg, set.reps >= g.reps { toast("Goal reached 🎯", good: true) }
                var after = active!.lift[e]; after.sets[s] = set
                let allDone = after.sets.allSatisfy(\.done)
                let next = active!.lift.indices.contains(e + 1) ? active!.lift[e + 1].name : nil
                startRest(RestInfo(exercise: name, setNumber: s + 1, totalSets: after.sets.count, exerciseDone: allDone, next: next))
            }
        } else { set.pr = false }
        setBinding(sec, e, s).wrappedValue = set
    }

    // MARK: rest timer, sound, haptics
    struct RestInfo {
        var exercise: String
        var setNumber: Int
        var totalSets: Int
        var exerciseDone: Bool
        var next: String?
    }

    func startRest(_ info: RestInfo) {
        guard restOn, active?.pausedAt == nil else { return }
        let end = Date().addingTimeInterval(60)
        restEnd = end
        restTask?.cancel()
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        if info.exerciseDone {
            content.title = "\(info.exercise) done ✓"
            content.body = info.next.map { "Rest is over. Next: \($0)" } ?? "Rest is over. Last exercise done. Finish your workout."
            content.sound = UNNotificationSound(named: UNNotificationSoundName("done.wav"))
        } else {
            content.title = "Rest over: \(info.exercise)"
            content.body = "Set \(info.setNumber) done. Next is set \(info.setNumber + 1) of \(info.totalSets)."
            content.sound = UNNotificationSound(named: UNNotificationSoundName("rest.wav"))
        }
        content.interruptionLevel = .timeSensitive
        center.add(UNNotificationRequest(identifier: "rest", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: false)))
        let old = activity; activity = nil
        Task { await old?.end(nil, dismissalPolicy: .immediate) }
        if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: RestAttributes(name: info.exercise),
                                             content: .init(state: .init(end: end), staleDate: end), pushType: nil)
        }
        let done = info.exerciseDone
        restTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.restEnd = nil
            let act = self.activity; self.activity = nil
            Task { await act?.end(nil, dismissalPolicy: .immediate) }
            self.notify(.warning)
            self.chime(done ? "done" : "rest")
        }
    }

    // MARK: pause and resume
    func pauseWorkout() {
        guard active != nil, active?.pausedAt == nil else { return }
        active?.pausedAt = Date()
        endRest()
        saveActive(); buzz(.medium)
    }

    func resumeWorkout() {
        guard let p = active?.pausedAt else { return }
        active?.pausedTotal += Date().timeIntervalSince(p)
        active?.pausedAt = nil
        saveActive(); buzz(.medium)
    }

    // MARK: goals
    func goal(for name: String) -> ExerciseGoal? { goals.first { $0.name == name && !$0.deleted } }

    func setGoal(_ name: String, kg: Double, reps: Int) {
        let g = ExerciseGoal(name: name, kg: kg, reps: max(1, reps))
        if let i = goals.firstIndex(where: { $0.name == name }) { goals[i] = g } else { goals.append(g) }
        save()
    }

    func clearGoal(_ name: String) {
        if let i = goals.firstIndex(where: { $0.name == name }) { goals[i].deleted = true; goals[i].updatedAt = Date() }
        save()
    }

    /// Best weight lifted for at least `reps` reps, from finished workouts.
    func bestKg(for name: String, reps: Int) -> Double {
        workouts.flatMap(\.lift).filter { $0.name == name }.flatMap(\.sets)
            .filter { $0.done && $0.reps >= reps }.map(\.kg).max() ?? 0
    }

    func buzz(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsOn else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
    func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard hapticsOn else { return }
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    func chime(_ kind: String = "rest") {
        guard let url = Bundle.main.url(forResource: kind, withExtension: "wav") else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    func toast(_ text: String, good: Bool = false) {
        toastText = text; toastGood = good
        Task { try? await Task.sleep(nanoseconds: 1_600_000_000); if toastText == text { toastText = nil } }
    }

    // MARK: stats
    private var cal: Calendar { Calendar(identifier: .gregorian) }

    func workoutDays() -> Set<Date> { Set(workouts.map { cal.startOfDay(for: $0.start) }) }

    func workout(on day: Date) -> Workout? {
        workouts.filter { cal.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }.first
    }

    /// Weekdays in a row with a workout. Weekends never count and never break it.
    func streak() -> (current: Int, best: Int) {
        let days = workoutDays()
        let today = cal.startOfDay(for: Date())
        guard let first = days.min() else { return (0, 0) }
        var best = 0, run = 0
        var d = first
        while d <= today {
            if !cal.isDateInWeekend(d) {
                if days.contains(d) { run += 1; best = max(best, run) }
                else if d != today { run = 0 }
            }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        var cur = 0
        d = today
        while d >= first {
            if !cal.isDateInWeekend(d) {
                if days.contains(d) { cur += 1 } else if d != today { break }
            }
            d = cal.date(byAdding: .day, value: -1, to: d)!
        }
        return (cur, best)
    }

    func count(inMonthOffset off: Int) -> Int {
        let base = cal.date(byAdding: .month, value: off, to: Date())!
        return Set(workouts.filter { cal.isDate($0.start, equalTo: base, toGranularity: .month) }.map { cal.startOfDay(for: $0.start) }).count
    }

    func weeklyCounts(_ n: Int = 8) -> [(Date, Int)] {
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        return (0..<n).reversed().map { i in
            let ws = cal.date(byAdding: .weekOfYear, value: -i, to: start)!
            let we = cal.date(byAdding: .day, value: 7, to: ws)!
            return (ws, Set(workouts.filter { $0.start >= ws && $0.start < we }.map { cal.startOfDay(for: $0.start) }).count)
        }
    }

    func records() -> [(String, LoggedSet)] {
        let names = Set(workouts.flatMap { $0.lift.map(\.name) })
        return names.compactMap { n in bestSet(for: n).map { (n, $0) } }
            .filter { $0.1.kg > 0 }
            .sorted { $0.1.kg > $1.1.kg }.prefix(5).map { $0 }
    }

    func logWeight(_ kg: Double) {
        let day = cal.startOfDay(for: Date())
        weights.removeAll { cal.isDate($0.date, inSameDayAs: day) }
        weights.append(BodyWeight(date: day, kg: kg)); save()
    }

    func logMeasurement(_ kind: String, _ v: Double) {
        let day = cal.startOfDay(for: Date())
        measurements.removeAll { $0.kind == kind && cal.isDate($0.date, inSameDayAs: day) }
        measurements.append(Measurement(kind: kind, date: day, value: v)); save()
    }
    func series(_ kind: String) -> [Measurement] { measurements.filter { $0.kind == kind }.sorted { $0.date < $1.date } }

    // MARK: backup
    func backupData() -> Data? { try? Self.encoder.encode(snapshot) }

    func restore(_ data: Data) -> Bool {
        guard let s = try? Self.decoder.decode(Snapshot.self, from: data) else { return false }
        templates = s.templates; workouts = s.workouts; weights = s.weights; measurements = s.measurements ?? []; save(); return true
    }

    // MARK: CSV in Strong's format (export and import use the same columns)
    func csv() -> String {
        let df = Self.csvDate
        var out = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE\n"
        func q(_ t: String) -> String { "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        for w in workouts.sorted(by: { $0.start < $1.start }) {
            let m = w.minutes
            let dur = m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
            for e in w.stretch + w.lift {
                for (i, s) in e.sets.filter(\.done).enumerated() {
                    let kg = e.timed ? "0.0" : fmtKg(s.kg)
                    let reps = e.timed ? "0.0" : "\(s.reps).0"
                    let sec = e.timed ? "\(s.reps).0" : "0.0"
                    out += "\(df.string(from: w.start)),\(q(w.name)),\(dur),\(q(e.name)),\(i + 1),\(kg),\(reps),0,\(sec),\n"
                }
            }
        }
        return out
    }

    static var csvDate: DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f
    }

    private static func csvRows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = "", inQ = false
        let chars = Array(text.unicodeScalars.filter { $0 != "\u{FEFF}" })
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQ {
                if c == "\"" { if i + 1 < chars.count, chars[i + 1] == "\"" { field.unicodeScalars.append(c); i += 1 } else { inQ = false } }
                else { field.unicodeScalars.append(c) }
            } else if c == "\"" { inQ = true }
            else if c == "," { row.append(field); field = "" }
            else if c == "\n" || c == "\r" {
                if c == "\r", i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
                row.append(field); field = ""
                if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
                row = []
            } else { field.unicodeScalars.append(c) }
            i += 1
        }
        row.append(field)
        if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
        return rows
    }

    private static func minutes(_ d: String) -> Int {
        func part(_ u: String) -> Int {
            guard let r = d.range(of: "(\\d+)\(u)", options: .regularExpression) else { return 0 }
            return Int(d[r].dropLast()) ?? 0
        }
        let m = part("h") * 60 + part("m") + (part("s") > 0 ? 1 : 0)
        return (m <= 0 || m > 360) ? 60 : m   // Strong has a few broken durations
    }

    /// Reads a Strong export. Adds the workouts to history (skips ones already there)
    /// and makes templates from the current split. Returns number of workouts added.
    @discardableResult
    func importCSV(_ text: String) -> Int {
        let rows = Self.csvRows(text)
        guard let head = rows.first, let iD = head.firstIndex(of: "Date"), let iN = head.firstIndex(of: "Workout Name"),
              let iU = head.firstIndex(of: "Duration"), let iE = head.firstIndex(of: "Exercise Name"),
              let iO = head.firstIndex(of: "Set Order"), let iW = head.firstIndex(of: "Weight"),
              let iR = head.firstIndex(of: "Reps"), let iS = head.firstIndex(of: "Seconds") else { return 0 }
        let df = Self.csvDate
        var order: [String] = []
        var groups: [String: (start: Date, name: String, dur: Int, ex: [String], sets: [String: [LoggedSet]], timed: Set<String>)] = [:]
        for r in rows.dropFirst() where r.count > max(iD, iN, iU, iE, iO, iW, iR, iS) {
            guard r[iO] != "Rest Timer", let start = df.date(from: r[iD]) else { continue }
            let kg = Double(r[iW]) ?? 0, reps = Int(Double(r[iR]) ?? 0), sec = Int(Double(r[iS]) ?? 0)
            if kg == 0 && reps == 0 && sec == 0 { continue }
            let name = r[iN].trimmingCharacters(in: .whitespaces), ex = r[iE]
            let key = r[iD] + "|" + name
            if groups[key] == nil { groups[key] = (start, name, Self.minutes(r[iU]), [], [:], []); order.append(key) }
            if groups[key]!.sets[ex] == nil { groups[key]!.ex.append(ex); groups[key]!.sets[ex] = [] }
            let timed = sec > 0 && reps == 0
            if timed { groups[key]!.timed.insert(ex) }
            groups[key]!.sets[ex]!.append(LoggedSet(kg: timed ? 0 : kg, reps: timed ? sec : reps, done: true))
        }
        var added = 0
        for key in order {
            let g = groups[key]!
            if workouts.contains(where: { abs($0.start.timeIntervalSince(g.start)) < 1 && $0.name == g.name }) { continue }
            let blocks = g.ex.map { LoggedEx(name: $0, timed: g.timed.contains($0), sets: g.sets[$0]!) }
            workouts.append(Workout(templateID: Self.slug(g.name), name: g.name, start: g.start,
                                    end: g.start.addingTimeInterval(Double(g.dur) * 60),
                                    lift: blocks.filter { !$0.timed }, stretch: blocks.filter(\.timed)))
            added += 1
        }
        makeSplitTemplates(from: order.map { groups[$0]! })
        save()
        return added
    }

    private static func slug(_ s: String) -> String {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    }

    /// Your Strong workouts are 3 big sessions. In the app they live as 5 templates,
    /// so each big session is cut into its parts. Every part gets a stretch warm-up.
    private static let splitMap: [String: [(id: String, name: String, stretch: String, ex: [String])]] = [
        "Push Pull Heavy": [
            ("push", "Push", "stretch-push", ["Bench Press (Barbell)", "Incline Bench Press (Dumbbell)", "Dumbbell Shoulder Press",
                                            "Lateral Raise (Dumbbell)", "Triceps Extension (Cable)", "Chest Fly"]),
            ("pull", "Pull", "stretch-pull", ["Pull Up", "Lat Pulldown (Machine)", "Seated Row (Cable)", "Shrug (Dumbbell)",
                                            "Bent Over Row (Barbell)", "Bicep Curl (Barbell)", "Hammer Curl (Dumbbell)"])],
        "Legs Abs Heavy": [
            ("legs", "Legs", "stretch-legs", ["Squat (Barbell)", "Leg Extension (Machine)", "Calf Press on Leg Press"]),
            ("lower", "Lower Body", "stretch-legs", ["Stiff Leg Deadlift (Dumbbell)", "Crunch", "Cross Body Crunch", "Hanging Leg Raise"])],
        "Upper Body Hypertrophy": [
            ("upper", "Upper Body", "stretch-push", [])],   // empty = the whole session
    ]

    /// Current split = workout names done recently (within 120 days of the newest one) at least 3 times.
    private func makeSplitTemplates(from list: [(start: Date, name: String, dur: Int, ex: [String], sets: [String: [LoggedSet]], timed: Set<String>)]) {
        guard let newest = list.map(\.start).max() else { return }
        let names = Dictionary(grouping: list, by: \.name)
        let current = names.filter { _, v in
            v.count >= 3 && newest.timeIntervalSince(v.map(\.start).max()!) < 120 * 86400
        }
        var parts: [(Template, Date)] = []
        for (name, v) in current {
            let latest = v.max { $0.start < $1.start }!
            let first = v.map(\.start).min()!
            func make(_ id: String, _ title: String, _ stretch: String, _ only: [String]) -> Template {
                let exs = latest.ex.filter { only.isEmpty || only.contains($0) }.map { e -> TemplateEx in
                    var x = TemplateEx(name: e, sets: 1, reps: 10, kg: 0, timed: latest.timed.contains(e))
                    x.setPlans = latest.sets[e]!.map { SetPlan(kg: $0.kg, reps: $0.reps) }
                    return x
                }
                return Template(id: id, name: title, exercises: exs, stretchID: stretch)
            }
            if let groups = Self.splitMap[name] {
                for g in groups { parts.append((make(g.id, g.name, g.stretch, g.ex), first)) }
                // the combined template is replaced by its parts
                if let i = templates.firstIndex(where: { $0.id == Self.slug(name) }) { templates[i].deleted = true; templates[i].updatedAt = Date() }
            } else {
                parts.append((make(Self.slug(name), name, "stretch-push", []), first))
            }
        }
        // keep the order Push, Pull, Legs, Lower, Upper for known parts, then others by date
        let known = ["push", "pull", "legs", "upper", "lower"]
        parts.sort { a, b in
            let x = known.firstIndex(of: a.0.id) ?? 99, y = known.firstIndex(of: b.0.id) ?? 99
            return x != y ? x < y : a.1 < b.1
        }
        for (n, p) in parts.enumerated() {
            var t = p.0; t.order = n
            if let old = templates.first(where: { $0.id == t.id && !$0.deleted }),
               old.exercises.contains(where: { $0.plan != nil }),
               Set(old.exercises.map(\.name)).intersection(t.exercises.map(\.name)).count * 2 >= t.exercises.count {
                continue   // already filled from Strong, keep any edits made in the app
            }
            if let i = templates.firstIndex(where: { $0.id == t.id }) { templates[i] = t } else { templates.append(t) }
        }
    }

    // MARK: merge from another device
    func merge(_ s: Snapshot) {
        for t in s.templates {
            if let i = templates.firstIndex(where: { $0.id == t.id }) {
                if t.updatedAt > templates[i].updatedAt { templates[i] = t }
            } else { templates.append(t) }
        }
        for w in s.workouts {
            if let i = workouts.firstIndex(where: { $0.id == w.id }) {
                if w.updatedAt > workouts[i].updatedAt { workouts[i] = w }
            } else { workouts.append(w) }
        }
        for g in s.goals ?? [] {
            if let i = goals.firstIndex(where: { $0.name == g.name }) {
                if g.updatedAt > goals[i].updatedAt { goals[i] = g }
            } else { goals.append(g) }
        }
        for m in s.measurements ?? [] where !measurements.contains(where: { $0.id == m.id }) { measurements.append(m) }
        for b in s.weights where !measurements.contains(where: { $0.kind == "Weight" && $0.date == b.date }) { measurements.append(Measurement(kind: "Weight", date: b.date, value: b.kg)) }
        save()
    }
}
