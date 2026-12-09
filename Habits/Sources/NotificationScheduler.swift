import Foundation
import SwiftData
import UserNotifications

/// Reminder settings. Kept in the app group so widgets and Siri use the same ones.
enum NotificationPrefs {
    private static var d: UserDefaults { AppData.defaults }
    private static func flag(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) as? Bool ?? fallback }
    private static func minutes(_ key: String, _ fallback: Int) -> Int { d.object(forKey: key) as? Int ?? fallback }

    static var master: Bool { flag("notifOn", false) }
    static var morning: Bool { flag("notifMorning", true) }
    static var morningMinutes: Int { minutes("notifMorningMin", 8 * 60) }
    static var evening: Bool { flag("notifEvening", true) }
    static var eveningMinutes: Int { minutes("notifEveningMin", 20 * 60 + 30) }
    static var habit: Bool { flag("notifHabit", true) }
    static var weekly: Bool { flag("notifWeekly", true) }
}

/// Plans local notifications for the next few days. Run it after every change, so nothing
/// is sent for habits you already did. Same ids every time, so it never makes duplicates.
enum NotificationScheduler {
    static let category = "HABIT_ACTIONS"
    private static let prefix = "hb."
    private static let days = 6
    private static let maxPending = 60
    private static let maxHabitRemindersPerDay = 4

    /// Test runs and other hosts have no notification center.
    static var available: Bool {
        let ext = Bundle.main.bundleURL.pathExtension
        return ext == "app" || ext == "appex"
    }

    static func registerCategories() {
        guard available else { return }
        let done = UNNotificationAction(identifier: "done", title: "Done", options: [])
        let small = UNNotificationAction(identifier: "minimal", title: "Small version", options: [])
        let skip = UNNotificationAction(identifier: "skip", title: "Skip today", options: [])
        let cat = UNNotificationCategory(identifier: category, actions: [done, small, skip],
                                         intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([cat])
    }

    static func requestAuthorization() async -> Bool {
        guard available else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    @MainActor
    static func rebuild(_ context: ModelContext) {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        guard NotificationPrefs.master else {
            Task {
                let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
            return
        }

        let habits = ((try? context.fetch(FetchDescriptor<Habit>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []).filter { !$0.archived }
        let engine = HabitEngine.make(weekStart: AppData.weekStart)
        let cal = engine.calendar
        let now = Date()
        let today = cal.startOfDay(for: now)
        var requests: [UNNotificationRequest] = []

        func make(_ id: String, day: Date, minutes: Int, title: String, body: String, habit: Habit? = nil) {
            guard let fire = cal.date(byAdding: .minute, value: minutes, to: day), fire > now.addingTimeInterval(10) else { return }
            let c = UNMutableNotificationContent()
            c.title = title
            c.body = body
            c.sound = .default
            if let habit {
                c.categoryIdentifier = category
                c.userInfo = ["habit": habit.id.uuidString]
            }
            let parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            requests.append(UNNotificationRequest(identifier: prefix + id, content: c,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }

        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: offset, to: today) else { continue }
            let key = "\(cal.component(.year, from: day))\(cal.component(.month, from: day))\(cal.component(.day, from: day))"

            // What is still open on this day. Future days are assumed open.
            func isOpen(_ h: Habit) -> Bool {
                let s = h.snapshot(calendar: cal)
                if engine.isPaused(s, on: day) { return false }
                let p = engine.periodStart(day, h.type)
                if offset == 0 { return engine.status(s, period: p, today: today) == .pending }
                return cal.startOfDay(for: h.createdAt) <= day
            }
            let dailies = habits.filter { $0.type == .daily && isOpen($0) }

            if NotificationPrefs.morning {
                let focus = engine.focusHabits(habits, today: day).filter(isOpen)
                if !focus.isEmpty {
                    make("m.\(key)", day: day, minutes: NotificationPrefs.morningMinutes,
                         title: "Today's focus", body: focus.map(\.name).joined(separator: " · "))
                }
            }

            if NotificationPrefs.habit {
                let list = dailies.compactMap { h -> (Habit, Int)? in
                    let t = h.reminderMinutes >= 0 ? h.reminderMinutes : h.anchor.defaultMinutes
                    return t.map { (h, $0) }
                }.sorted { $0.1 < $1.1 }.prefix(maxHabitRemindersPerDay)
                for (h, t) in list {
                    let lead = h.anchor == .none ? "" : h.anchor.title + ". "
                    let body = h.minimumText.isEmpty ? lead + "Time for it."
                                                     : lead + "Full or small version (\(h.minimumText)). Both count."
                    make("h.\(key).\(h.id.uuidString)", day: day, minutes: t, title: h.name, body: body, habit: h)
                }
            }

            if NotificationPrefs.evening, !dailies.isEmpty {
                if offset == 0, let small = dailies.first(where: { !$0.minimumText.isEmpty }) {
                    make("e.\(key)", day: day, minutes: NotificationPrefs.eveningMinutes,
                         title: "\(dailies.count) left today",
                         body: "Tired? A small version counts: \(small.name), \(small.minimumText).", habit: small)
                } else if offset == 0 {
                    make("e.\(key)", day: day, minutes: NotificationPrefs.eveningMinutes,
                         title: "\(dailies.count) left today",
                         body: dailies.prefix(3).map(\.name).joined(separator: " · "))
                } else {
                    make("e.\(key)", day: day, minutes: NotificationPrefs.eveningMinutes,
                         title: "Evening check-in", body: "Anything left? A small version still counts.")
                }
            }

            if NotificationPrefs.weekly, cal.component(.weekday, from: day) == 1 {
                make("w.\(key)", day: day, minutes: 19 * 60, title: "Your week",
                     body: "Four lines on how the week went. Open Habits to see them.")
            }
        }

        let planned = requests.sorted {
            ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
                < ($1.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
        }.prefix(maxPending)
        let keep = Set(planned.map(\.identifier))
        let toAdd = Array(planned)
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let stale = await center.pendingNotificationRequests().map(\.identifier)
                .filter { $0.hasPrefix(prefix) && !keep.contains($0) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for r in toAdd { try? await center.add(r) }
        }
    }
}

/// Handles taps on notification buttons: Done, Small version, Skip today.
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationHandler()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let id = response.notification.request.content.userInfo["habit"] as? String else { return }
        let action = response.actionIdentifier
        await MainActor.run {
            let context = ModelContext(AppData.container)
            let all = (try? context.fetch(FetchDescriptor<Habit>())) ?? []
            guard let h = all.first(where: { $0.id.uuidString == id }) else { return }
            let engine = HabitEngine.make(weekStart: AppData.weekStart)
            let today = engine.calendar.startOfDay(for: .now)
            let actions = HabitActions(context: context, engine: engine)
            switch action {
            case "done": actions.setCount(h, on: today, to: max(h.goal, 1))
            case "minimal": actions.setMinimal(h, on: today)
            case "skip": actions.setSkipped(h, on: today, skipped: true, reason: "")
            default: break
            }
        }
    }
}
