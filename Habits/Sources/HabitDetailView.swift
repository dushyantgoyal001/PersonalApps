import SwiftUI
import SwiftData

struct HabitDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("weekStart") private var weekStart = 2

    let habit: Habit

    @State private var showException = false
    @State private var showPause = false
    @State private var showEdit = false
    @State private var confirmDelete = false

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let snap = habit.snapshot(calendar: engine.calendar)
        let streak = engine.streak(snap, today: today)
        let used = engine.exceptionsUsed(snap, inMonthOf: today)
        let paused = engine.isPaused(snap, on: today)
        let upcoming = habit.liveExceptions
            .filter { $0.date >= engine.periodStart(today.addingTimeInterval(-86_400 * 31), habit.type) }
            .sorted { $0.date > $1.date }

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(habit.name).font(.serif(32)).foregroundStyle(Theme.ink)
                Text(habit.type.goalDescription(habit.goal) + (paused ? " · Paused" : ""))
                    .foregroundStyle(Theme.mute)
                    .padding(.bottom, 24)

                HStack(alignment: .top, spacing: 36) {
                    stat("Current") {
                        HStack(spacing: 6) {
                            Image(systemName: "flame.fill")
                                .foregroundStyle(streak.isIce ? Theme.ice : (streak.current > 0 ? Theme.flame : Theme.faint))
                            Text("\(streak.current)")
                        }
                    }
                    stat("Best") { Text("\(streak.best)") }
                    stat("Unit") { Text(habit.type.word + "s").font(.system(size: 17)) }
                }
                .padding(.bottom, 24)

                if let gp = engine.goalProgress(snap, totalGoal: habit.totalGoal) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(gp.reached ? "Goal reached" : "Goal").foregroundStyle(Theme.mute)
                            Spacer()
                            Text("\(gp.done) of \(gp.total) \(habit.type.word)s").foregroundStyle(Theme.ink)
                        }
                        ProgressView(value: gp.fraction).tint(gp.reached ? Theme.done : Theme.flame)
                    }
                    .padding(.vertical, 12)
                    Divider().overlay(Theme.line)
                }
                line("Exceptions this month", "\(used) of \(habit.maxExceptionsPerMonth)")

                SectionLabel(text: "Trend").padding(.top, 20).padding(.bottom, 10)
                HabitTrendView(habit: habit)

                SectionLabel(text: "History").padding(.top, 20).padding(.bottom, 10)
                historyGrid(engine: engine, snap: snap, today: today)

                if !upcoming.isEmpty {
                    SectionLabel(text: "Exceptions").padding(.top, 20).padding(.bottom, 4)
                    ForEach(upcoming) { e in
                        HStack {
                            Image(systemName: "flame.fill").foregroundStyle(Theme.ice).font(.system(size: 12))
                            Text(label(for: e.date))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Button("Remove") {
                                HabitActions(context: context, engine: engine).removeException(e)
                            }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(Theme.mute)
                        }
                        .padding(.vertical, 8)
                        Divider().overlay(Theme.line)
                    }
                }

                VStack(spacing: 10) {
                    Button { showException = true } label: {
                        Text("Mark exception").frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ice))
                            .foregroundStyle(Theme.bg)
                            .fontWeight(.semibold)
                    }
                    .buttonStyle(.plain)
                    .disabled(habit.maxExceptionsPerMonth == 0)
                    .opacity(habit.maxExceptionsPerMonth == 0 ? 0.35 : 1)

                    HStack {
                        if paused {
                            Button("Resume habit") {
                                HabitActions(context: context, engine: engine).resume(habit, today: today)
                            }
                        } else {
                            Button("Pause habit") { showPause = true }
                        }
                        Spacer()
                        Button("Edit") { showEdit = true }
                        Spacer()
                        Button(habit.archived ? "Unarchive" : "Archive") {
                            habit.archived.toggle()
                            habit.touch()
                            try? context.save()
                            if habit.archived { dismiss() }
                        }
                        Spacer()
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.mute)
                    .padding(.top, 8)
                }
                .padding(.top, 28)
            }
            .padding(20)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .sheet(isPresented: $showException) { ExceptionView(habit: habit) }
        .sheet(isPresented: $showPause) { PauseView(habit: habit) }
        .sheet(isPresented: $showEdit) { AddEditHabitView(habit: habit) }
        .confirmationDialog("Delete \(habit.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete habit and its history", role: .destructive) {
                HabitActions(context: context, engine: engine).delete(habit)
                dismiss()
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func historyGrid(engine: HabitEngine, snap: HabitSnapshot, today: Date) -> some View {
        let n = habit.type == .daily ? 35 : (habit.type == .weekly ? 12 : 6)
        let cols = habit.type == .daily ? 7 : (habit.type == .weekly ? 6 : 6)
        let counts = engine.periodCounts(snap)
        let current = engine.periodStart(today, habit.type)
        let periods = (0..<n).reversed().map { engine.shift(current, habit.type, by: -$0) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols), spacing: 8) {
            ForEach(periods, id: \.self) { p in
                let st = engine.status(snap, period: p, today: today, counts: counts)
                ZStack {
                    switch st {
                    case .met: Circle().fill(Theme.done)
                    case .exception: Circle().fill(Theme.ice)
                    case .missed:
                        if habit.type == .daily && snap.crossed.contains(p) {
                            Circle().stroke(Theme.warn, lineWidth: 1)
                            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.warn)
                        } else {
                            Circle().stroke(Theme.warn.opacity(0.7), lineWidth: 1)
                        }
                    case .paused: Circle().fill(Theme.line)
                    default: Circle().stroke(Theme.line, lineWidth: 1)
                    }
                }
                .frame(height: 28)
                .opacity(st == .notStarted ? 0.25 : 1)
            }
        }
    }

    private func label(for date: Date) -> String {
        switch habit.type {
        case .daily: return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .weekly: return "Week of " + date.formatted(.dateTime.day().month(.abbreviated))
        case .monthly: return date.formatted(.dateTime.month(.wide).year())
        }
    }

    private func stat<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content().font(.serif(34)).foregroundStyle(Theme.ink)
            Text(title).font(.caption).foregroundStyle(Theme.mute)
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).foregroundStyle(Theme.mute)
                Spacer()
                Text(value).foregroundStyle(Theme.ink)
            }
            .padding(.vertical, 12)
            Divider().overlay(Theme.line)
        }
    }
}
