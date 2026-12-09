import SwiftUI
import SwiftData

struct AddEditHabitView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allHabits: [Habit]

    var habit: Habit?

    @State private var name = ""
    @State private var type: HabitType = .daily
    @State private var goal = 1
    @State private var maxEx = 2
    @State private var target = 80
    @State private var totalGoal = 0
    @State private var minimumText = ""
    @State private var anchor: StackAnchor = .none
    @State private var remind = false
    @State private var remindAt = Calendar.current.date(from: DateComponents(hour: 9, minute: 0)) ?? .now
    @State private var pinned = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                }
                Section {
                    Picker("Repeat", selection: $type) {
                        ForEach(HabitType.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: $goal, in: 1...type.maxGoal) {
                        Text(type.goalDescription(goal))
                    }
                } header: {
                    Text("Goal")
                }
                Section {
                    TextField("Small version, like 2 pages", text: $minimumText)
                } header: {
                    Text("Small version")
                } footer: {
                    Text("On a bad day, doing this still counts as done.")
                }
                Section {
                    Picker("Do it", selection: $anchor) {
                        ForEach(StackAnchor.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Remind me at a set time", isOn: $remind)
                    if remind {
                        DatePicker("Time", selection: $remindAt, displayedComponents: .hourAndMinute)
                    }
                    Toggle("Pin to today's focus", isOn: $pinned)
                } header: {
                    Text("Routine")
                } footer: {
                    Text("Tie it to something you already do. Without a set time, a routine uses a default time. Turn on notifications in Settings.")
                }
                Section {
                    Toggle("Long-term goal", isOn: Binding(get: { totalGoal > 0 }, set: { totalGoal = $0 ? 30 : 0 }))
                    if totalGoal > 0 {
                        Stepper(value: $totalGoal, in: 1...3650) {
                            Text("Finish \(totalGoal) \(type.word)s in total")
                        }
                    }
                } footer: {
                    Text("Track progress toward a bigger goal, like 100 days.")
                }
                Section {
                    Stepper(value: $maxEx, in: 0...10) {
                        Text("Max exceptions per month: \(maxEx)")
                    }
                } footer: {
                    Text("Days, weeks or months you can skip on a trip without losing the streak. 0 means none.")
                }
                Section {
                    Stepper(value: $target, in: 10...100, step: 5) {
                        Text("Target attendance: \(target)%")
                    }
                } footer: {
                    Text("You get a note when you mark this habit: on track or lagging.")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(habit == nil ? "New habit" : "Edit habit")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onChange(of: type) { _, new in goal = min(goal, new.maxGoal) }
        }
        .onAppear {
            if let h = habit {
                name = h.name; type = h.type; goal = h.goal; maxEx = h.maxExceptionsPerMonth; target = h.targetAttendance; totalGoal = h.totalGoal
                minimumText = h.minimumText; anchor = h.anchor; pinned = h.isPriority
                if h.reminderMinutes >= 0 {
                    remind = true
                    remindAt = Calendar.current.date(from: DateComponents(hour: h.reminderMinutes / 60, minute: h.reminderMinutes % 60)) ?? remindAt
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 440)
        #endif
    }

    private func apply(to h: Habit) {
        h.minimumText = minimumText.trimmingCharacters(in: .whitespaces)
        h.stackAnchorRaw = anchor.rawValue
        h.isPriority = pinned
        let c = Calendar.current.dateComponents([.hour, .minute], from: remindAt)
        h.reminderMinutes = remind ? (c.hour ?? 9) * 60 + (c.minute ?? 0) : -1
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let h = habit {
            h.name = trimmed
            h.type = type
            h.goal = goal
            h.maxExceptionsPerMonth = maxEx
            h.targetAttendance = target
            h.totalGoal = totalGoal
            apply(to: h)
            h.touch()
        } else {
            let order = (allHabits.filter { $0.type == type }.map(\.sortOrder).max() ?? -1) + 1
            let h = Habit(name: trimmed, type: type, goal: goal, maxExceptionsPerMonth: maxEx, sortOrder: order,
                          createdAt: Calendar.current.startOfDay(for: .now))
            h.targetAttendance = target
            h.totalGoal = totalGoal
            apply(to: h)
            context.insert(h)
        }
        try? context.save()
        NotificationScheduler.rebuild(context)
        dismiss()
    }
}
