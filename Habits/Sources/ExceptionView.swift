import SwiftUI
import SwiftData

struct ExceptionView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weekStart") private var weekStart = 2

    let habit: Habit

    @State private var from = Calendar.current.startOfDay(for: .now)
    @State private var to = Calendar.current.startOfDay(for: .now)

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let yesterday = engine.calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let plan = engine.exceptionPlan(habit.snapshot(calendar: engine.calendar), from: from, to: to)

        NavigationStack {
            Form {
                Section {
                    DatePicker("From", selection: $from, in: yesterday..., displayedComponents: .date)
                    DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
                }
                Section {
                    LabeledContent(habit.type == .daily ? "Days" : habit.type == .weekly ? "Weeks" : "Months",
                                   value: "\(plan.periods.count)")
                    LabeledContent("Allowed each month", value: "\(plan.maxPerMonth)")
                    LabeledContent("Left after this", value: "\(max(plan.left, 0))")
                } footer: {
                    if plan.periods.isEmpty {
                        Text("Nothing to cover. Those dates are already done or already marked.")
                    } else if !plan.allowed {
                        Text("Limit reached. Any more missed periods will break the streak.")
                            .foregroundStyle(Theme.warn)
                    } else if plan.left == 0 {
                        Text("This uses your last exception for the month.")
                            .foregroundStyle(Theme.warn)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Exception")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        HabitActions(context: context, engine: engine).addExceptions(habit, periods: plan.periods)
                        dismiss()
                    }
                    .disabled(!plan.allowed)
                }
            }
            .onChange(of: from) { _, new in if to < new { to = new } }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 400)
        #endif
    }
}
