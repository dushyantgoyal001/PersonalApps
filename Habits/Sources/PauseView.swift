import SwiftUI
import SwiftData

struct PauseView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weekStart") private var weekStart = 2

    let habit: Habit

    @State private var untilResume = false
    @State private var until = Calendar.current.date(byAdding: .day, value: 21, to: .now) ?? .now

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let tomorrow = engine.calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let streak = engine.streak(habit.snapshot(calendar: engine.calendar), today: today)

        NavigationStack {
            Form {
                Section {
                    LabeledContent("From", value: "Today")
                    Toggle("Until I resume", isOn: $untilResume)
                    if !untilResume {
                        DatePicker("Until", selection: $until, in: tomorrow..., displayedComponents: .date)
                    }
                    if streak.current > 0 {
                        LabeledContent("Current streak") {
                            FlameBadge(count: streak.current, unit: habit.type.unit, ice: streak.isIce)
                        }
                    }
                } footer: {
                    Text("The streak is kept. The habit is hidden from Today while paused.")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Pause \(habit.name)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pause") {
                        HabitActions(context: context, engine: engine)
                            .pause(habit, from: today, until: untilResume ? nil : until)
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
    }
}
