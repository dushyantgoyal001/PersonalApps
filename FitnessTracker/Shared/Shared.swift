import Foundation
import ActivityKit

let appGroupID = "group.com.dushyant.fitness"

struct WidgetSummary: Codable {
    var streak = 0
    var best = 0
    var month = 0
    var week: [Bool] = Array(repeating: false, count: 5)   // Mon...Fri this week
    var lastName = ""
    var lastDate: Date? = nil

    static func load() -> WidgetSummary {
        guard let d = UserDefaults(suiteName: appGroupID)?.data(forKey: "summary"),
              let s = try? JSONDecoder().decode(WidgetSummary.self, from: d) else { return WidgetSummary() }
        return s
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults(suiteName: appGroupID)?.set(d, forKey: "summary") }
    }
}

struct RestAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable { var end: Date }
    var name: String
}
