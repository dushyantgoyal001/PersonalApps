import SwiftUI
import SwiftData

struct HabitsListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @AppStorage("weekStart") private var weekStart = 2
    @State private var showAdd = false

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)

        NavigationStack {
            List {
                ForEach(HabitType.allCases) { type in
                    let items = habits.filter { $0.type == type && !$0.archived && !isPausedNow($0, engine, today) }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { h in
                                row(h, engine: engine, today: today)
                            }
                            .onMove { from, to in
                                var arr = items
                                arr.move(fromOffsets: from, toOffset: to)
                                for (i, h) in arr.enumerated() { h.sortOrder = i; h.touch() }
                                try? context.save()
                            }
                        } header: {
                            SectionLabel(text: type.title)
                        }
                    }
                }

                let paused = habits.filter { !$0.archived && isPausedNow($0, engine, today) }
                if !paused.isEmpty {
                    Section {
                        ForEach(paused) { h in
                            row(h, engine: engine, today: today).opacity(0.5)
                        }
                    } header: {
                        SectionLabel(text: "Paused")
                    }
                }

                let archived = habits.filter { $0.archived }
                if !archived.isEmpty {
                    Section {
                        ForEach(archived) { h in
                            row(h, engine: engine, today: today).opacity(0.4)
                        }
                    } header: {
                        SectionLabel(text: "Archived")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Habits")
            .navigationDestination(for: Habit.self) { HabitDetailView(habit: $0) }
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .overlay {
                if habits.isEmpty {
                    Text("No habits yet").foregroundStyle(Theme.mute)
                }
            }
            .sheet(isPresented: $showAdd) { AddEditHabitView(habit: nil) }
        }
    }

    private func isPausedNow(_ h: Habit, _ engine: HabitEngine, _ today: Date) -> Bool {
        engine.isPaused(h.snapshot(calendar: engine.calendar), on: today)
    }

    private func row(_ h: Habit, engine: HabitEngine, today: Date) -> some View {
        let streak = engine.streak(h.snapshot(calendar: engine.calendar), today: today)
        return NavigationLink(value: h) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.name).foregroundStyle(Theme.ink)
                    Text(h.type.goalDescription(h.goal))
                        .font(.caption)
                        .foregroundStyle(Theme.mute)
                }
                Spacer()
                if streak.current > 0 {
                    FlameBadge(count: streak.current, unit: h.type.unit, ice: streak.isIce)
                }
            }
        }
        .listRowBackground(Theme.bg)
    }
}
