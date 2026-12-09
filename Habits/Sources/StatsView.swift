import SwiftUI
import SwiftData

struct StatsView: View {
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @AppStorage("weekStart") private var weekStart = 2

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let active = habits.filter { !$0.archived }
        let snaps = active.map { $0.snapshot(calendar: engine.calendar) }
        let complete = engine.completeDays(snaps, inMonthOf: today, today: today).count

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink {
                        CompleteDaysView()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(complete)")
                                    .font(.serif(44))
                                    .foregroundStyle(Theme.ink)
                                Text("complete days in \(today.formatted(.dateTime.month(.wide)))")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.mute)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Theme.mute)
                        }
                        .padding(.vertical, 20)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Theme.line)

                    SectionLabel(text: "Attendance").padding(.top, 24).padding(.bottom, 4)
                    if active.isEmpty {
                        Text("No habits yet").foregroundStyle(Theme.mute).padding(.top, 12)
                    }
                    ForEach(Array(zip(active, snaps)), id: \.0.id) { habit, snap in
                        attendanceRow(habit, snap, engine: engine, today: today)
                        Divider().overlay(Theme.line)
                    }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.bg)
            .navigationTitle("Stats")
        }
    }

    private func attendanceRow(_ h: Habit, _ s: HabitSnapshot, engine: HabitEngine, today: Date) -> some View {
        let a = engine.attendance(s, today: today)
        let window = "\(h.type.attendanceWindow) \(h.type.word)s"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(h.name).font(.system(size: 17)).foregroundStyle(Theme.ink)
                Spacer()
                if let a {
                    Text("\(a.percent)%")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(a.percent >= h.targetAttendance ? Theme.done : Theme.warn)
                } else {
                    Text("–").foregroundStyle(Theme.mute)
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    if let a {
                        Capsule()
                            .fill(a.percent >= h.targetAttendance ? Theme.done : Theme.warn)
                            .frame(width: geo.size.width * Double(a.percent) / 100)
                    }
                    Rectangle().fill(Theme.ink.opacity(0.6))
                        .frame(width: 1.5, height: 8)
                        .offset(x: geo.size.width * Double(h.targetAttendance) / 100)
                }
            }
            .frame(height: 4)
            Text(a == nil ? "Not enough history yet" : "Last \(window) · target \(h.targetAttendance)%")
                .font(.caption)
                .foregroundStyle(Theme.mute)
        }
        .padding(.vertical, 14)
    }
}

struct CompleteDaysView: View {
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @AppStorage("weekStart") private var weekStart = 2
    @State private var month = Date()

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let cal = engine.calendar
        let today = cal.startOfDay(for: .now)
        let snaps = habits.filter { !$0.archived }.map { $0.snapshot(calendar: cal) }
        let monthStart = engine.monthStart(month)
        let complete = engine.completeDays(snaps, inMonthOf: monthStart, today: today)
        let daysInMonth = cal.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        let lead = (cal.component(.weekday, from: monthStart) - cal.firstWeekday + 7) % 7
        let canGoForward = monthStart < engine.monthStart(today)

        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Button { month = cal.date(byAdding: .month, value: -1, to: monthStart) ?? month } label: {
                        Image(systemName: "chevron.left")
                    }
                    Spacer()
                    Text(monthStart.formatted(.dateTime.month(.wide).year()))
                        .font(.serif(22)).foregroundStyle(Theme.ink)
                    Spacer()
                    Button { month = cal.date(byAdding: .month, value: 1, to: monthStart) ?? month } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!canGoForward)
                    .opacity(canGoForward ? 1 : 0.3)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.ink)

                VStack(spacing: 2) {
                    Text("\(complete.count)").font(.serif(54)).foregroundStyle(Theme.ink)
                    Text(complete.count == 1 ? "complete day" : "complete days")
                        .font(.subheadline).foregroundStyle(Theme.mute)
                }

                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 7)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(0..<7, id: \.self) { i in
                        let wd = (cal.firstWeekday - 1 + i) % 7
                        Text(cal.veryShortWeekdaySymbols[wd])
                            .font(.caption2).foregroundStyle(Theme.mute)
                    }
                    ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 36) }
                    ForEach(1...daysInMonth, id: \.self) { n in
                        let date = cal.date(byAdding: .day, value: n - 1, to: monthStart) ?? monthStart
                        let isDone = complete.contains(date)
                        let future = date > today
                        ZStack {
                            if isDone {
                                Circle().fill(Theme.done)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.bg)
                            } else {
                                Circle().stroke(Theme.line, lineWidth: 1)
                                Text("\(n)").font(.system(size: 12)).foregroundStyle(Theme.mute)
                            }
                        }
                        .frame(height: 36)
                        .opacity(future ? 0.35 : 1)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
        .navigationTitle("Complete days")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
