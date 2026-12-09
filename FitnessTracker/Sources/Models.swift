import Foundation

struct SetPlan: Codable, Hashable {
    var kg: Double
    var reps: Int      // reps, or seconds when timed
}

struct TemplateEx: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var sets: Int
    var reps: Int      // reps, or seconds when timed (same as the last set)
    var kg: Double
    var timed: Bool = false
    var plan: [SetPlan]? = nil     // one entry per set; old templates don't have it

    /// The target for every set. Old templates repeat one value for all sets.
    var setPlans: [SetPlan] {
        get { plan ?? Array(repeating: SetPlan(kg: kg, reps: reps), count: max(1, sets)) }
        set {
            let n = newValue.isEmpty ? [SetPlan(kg: kg, reps: reps)] : newValue
            plan = n; sets = n.count; kg = n.last!.kg; reps = n.last!.reps
        }
    }
}

struct Template: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var exercises: [TemplateEx]
    var stretchID: String? = nil
    var hidden = false
    var custom = false
    var deleted = false
    var order = 0
    var updatedAt = Date()
}

struct LoggedSet: Codable, Hashable, Identifiable {
    var id = UUID()
    var kg: Double
    var reps: Int
    var done = false
    var pr = false
}

struct LoggedEx: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var timed: Bool
    var sets: [LoggedSet]
    var note: String? = nil
}

struct Workout: Codable, Identifiable, Hashable {
    var id = UUID()
    var templateID: String
    var name: String
    var start: Date
    var end: Date
    var lift: [LoggedEx]
    var stretch: [LoggedEx]
    var updatedAt = Date()

    var minutes: Int { max(1, Int(end.timeIntervalSince(start) / 60)) }
    var volume: Double {
        lift.flatMap(\.sets).filter(\.done).reduce(0) { $0 + $1.kg * Double($1.reps) }
    }
    var prCount: Int { lift.flatMap(\.sets).filter(\.pr).count }
}

struct ActiveWorkout: Codable {
    var templateID: String
    var name: String
    var start: Date
    var phase: String          // "stretch" or "lift"
    var lift: [LoggedEx]
    var stretch: [LoggedEx]
    var initialLift: [LoggedEx]? = nil
    /// Set while the workout is paused.
    var pausedAt: Date? = nil
    /// Total time spent paused so far.
    var pausedTotal: TimeInterval = 0

    /// Workout time without the paused parts.
    func elapsed(at now: Date = Date()) -> TimeInterval {
        max(0, (pausedAt ?? now).timeIntervalSince(start) - pausedTotal)
    }
}

/// A target for one exercise: lift this weight (and reps) at least once.
struct ExerciseGoal: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var kg: Double
    var reps: Int = 1
    var updatedAt = Date()
    var deleted = false
}

struct BodyWeight: Codable, Hashable, Identifiable {
    var id: String { "\(Int(date.timeIntervalSince1970 / 86400))" }
    var date: Date
    var kg: Double
}

struct Measurement: Codable, Hashable, Identifiable {
    var kind: String
    var date: Date
    var value: Double
    var id: String { "\(kind)-\(Int(date.timeIntervalSince1970 / 86400))" }
}

enum MeasureKind {
    static let all = ["Weight", "Body fat", "Chest", "Waist", "Hips", "Arms", "Thighs"]
    static func unit(_ k: String) -> String { k == "Weight" ? "kg" : k == "Body fat" ? "%" : "cm" }
}

struct Snapshot: Codable {
    var version = 1
    var exportedAt = Date()
    var templates: [Template]
    var workouts: [Workout]
    var weights: [BodyWeight]
    var measurements: [Measurement]? = nil
    var goals: [ExerciseGoal]? = nil
}

/// Estimated one-rep max (Brzycki).
func est1RM(_ kg: Double, _ reps: Int) -> Double {
    guard kg > 0, reps > 0 else { return 0 }
    return reps == 1 ? kg : kg * 36 / (37 - Double(min(reps, 30)))
}

func fmtKg(_ v: Double) -> String {
    v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
}
