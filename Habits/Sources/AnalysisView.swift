#if os(macOS)
import SwiftUI
import SwiftData

/// Mac only: a year view, a comparison of habits, and the best weekdays.
struct AnalysisView: View {
    @Query(sort: \Habit.sortOrder) private var habits: [Habit]
    @AppStorage("weekStart") private var weekStart = 2
    @State private var mode: Mode = .year
    @State private var selected: UUID?   // nil = all habits

    enum Mode: String, CaseIterable, Identifiable {
        case year = "Year", compare = "Compare", weekdays = "Weekdays"
        var id: String { rawValue }
    }

    var body: some View {
        let engine = HabitEngine.make(weekStart: weekStart)
        let today = engine.calendar.startOfDay(for: .now)
        let active = habits.filter { !$0.archived }
        let snaps = active.map { $0.snapshot(calendar: engine.calendar) }

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Analysis").font(.serif(34)).foregroundStyle(Theme.ink)

                HStack {
                    Picker("", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 280)
                    Spacer()
                    if mode != .compare {
                        Picker("Habit", selection: $selected) {
                            Text("All habits").tag(UUID?.none)
                            ForEach(active) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 200)
                    }
                }

                if active.isEmpty {
                    Text("No habits yet").foregroundStyle(Theme.mute)
                } else {
                    switch mode {
                    case .year: yearView(engine: engine, today: today, active: active, snaps: snaps)
                    case .compare: compareView(engine: engine, today: today, active: active, snaps: snaps)
                    case .weekdays: weekdayView(engine: engine, today: today, active: active, snaps: snaps)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
    }

    // MARK: Year

    private enum Cell { case done, exception, missed, empty }

    private func cell(_ day: Date, engine: HabitEngine, today: Date, active: [Habit], snaps: [HabitSnapshot]) -> Cell {
        if let id = selected, let i = active.firstIndex(where: { $0.id == id }) {
            let s = snaps[i]
            switch engine.status(s, period: engine.periodStart(day, s.type), today: today) {
            case .met: return .done
            case .exception: return .exception
            case .missed: return .missed
            default: return .empty
            }
        }
        return engine.isDayComplete(snaps, day: day, today: today) ? .done : .empty
    }

    private func yearView(engine: HabitEngine, today: Date, active: [Habit], snaps: [HabitSnapshot]) -> some View {
        let cal = engine.calendar
        // 53 weeks ending with the week of today.
        let weekEnd = engine.periodStart(today, .weekly)
        let first = cal.date(byAdding: .weekOfYear, value: -52, to: weekEnd) ?? weekEnd
        var doneDays = 0
        var grid: [[(Date, Cell)?]] = []
        for w in 0..<53 {
            var col: [(Date, Cell)?] = []
            for d in 0..<7 {
                let start = cal.date(byAdding: .weekOfYear, value: w, to: first) ?? first
                let day = cal.date(byAdding: .day, value: d, to: start) ?? start
                if day > today { col.append(nil); continue }
                let c = cell(day, engine: engine, today: today, active: active, snaps: snaps)
                if c == .done { doneDays += 1 }
                col.append((day, c))
            }
            grid.append(col)
        }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(doneDays)").font(.serif(44)).foregroundStyle(Theme.ink)
                Text(selected == nil ? "complete days in the last year" : "days done in the last year")
                    .foregroundStyle(Theme.mute)
            }
            GeometryReader { geo in
                let gap: CGFloat = 3
                let size = max(6, (geo.size.width - gap * 52) / 53)
                HStack(alignment: .top, spacing: gap) {
                    ForEach(0..<53, id: \.self) { w in
                        VStack(spacing: gap) {
                            ForEach(0..<7, id: \.self) { d in
                                if let item = grid[w][d] {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(color(item.1))
                                        .frame(width: size, height: size)
                                        .help(item.0.formatted(date: .abbreviated, time: .omitted))
                                } else {
                                    Color.clear.frame(width: size, height: size)
                                }
                            }
                        }
                    }
                }
            }
            .frame(height: 7 * 14 + 6 * 3)
            HStack(spacing: 14) {
                legend(Theme.done, selected == nil ? "Complete day" : "Done")
                if selected != nil { legend(Theme.ice, "Exception") }
                legend(Theme.line, "Not done")
            }
            .font(.caption)
            .foregroundStyle(Theme.mute)
        }
    }

    private func color(_ c: Cell) -> Color {
        switch c {
        case .done: return Theme.done
        case .exception: return Theme.ice
        case .missed, .empty: return Theme.line
        }
    }

    private func legend(_ c: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 10)
            Text(text)
        }
    }

    // MARK: Compare

    private func compareView(engine: HabitEngine, today: Date, active: [Habit], snaps: [HabitSnapshot]) -> some View {
        struct Row: Identifiable {
            let id: UUID; let name: String; let type: HabitType
            let attendance: Attendance?; let streak: StreakInfo; let target: Int
        }
        let rows = zip(active, snaps).map { h, s in
            Row(id: h.id, name: h.name, type: h.type, attendance: engine.attendance(s, today: today),
                streak: engine.streak(s, today: today), target: h.targetAttendance)
        }.sorted { ($0.attendance?.percent ?? -1) > ($1.attendance?.percent ?? -1) }

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Habit").frame(maxWidth: .infinity, alignment: .leading)
                Text("Attendance").frame(width: 240, alignment: .leading)
                Text("Streak").frame(width: 70, alignment: .trailing)
                Text("Best").frame(width: 70, alignment: .trailing)
            }
            .font(.caption).foregroundStyle(Theme.mute)
            .padding(.bottom, 8)
            Divider().overlay(Theme.line)
            ForEach(rows) { r in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name).foregroundStyle(Theme.ink)
                        Text(r.type.title).font(.caption).foregroundStyle(Theme.mute)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 10) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.line)
                                if let a = r.attendance {
                                    Capsule().fill(a.percent >= r.target ? Theme.done : Theme.warn)
                                        .frame(width: geo.size.width * Double(a.percent) / 100)
                                }
                            }
                        }
                        .frame(height: 5)
                        Text(r.attendance.map { "\($0.percent)%" } ?? "–")
                            .foregroundStyle(Theme.ink)
                            .frame(width: 44, alignment: .trailing)
                    }
                    .frame(width: 240)
                    Text("\(r.streak.current)\(r.type.unit)").foregroundStyle(Theme.ink).frame(width: 70, alignment: .trailing)
                    Text("\(r.streak.best)\(r.type.unit)").foregroundStyle(Theme.mute).frame(width: 70, alignment: .trailing)
                }
                .padding(.vertical, 14)
                Divider().overlay(Theme.line)
            }
        }
    }

    // MARK: Weekdays

    private func weekdayView(engine: HabitEngine, today: Date, active: [Habit], snaps: [HabitSnapshot]) -> some View {
        let cal = engine.calendar
        // Daily habits only: weekly and monthly habits have no weekday.
        var pairs = Array(zip(active, snaps)).filter { $0.0.type == .daily }
        if let id = selected { pairs = pairs.filter { $0.0.id == id } }

        var done = Array(repeating: 0, count: 8)    // index = weekday 1...7
        var due = Array(repeating: 0, count: 8)
        for (_, s) in pairs {
            let counts = engine.periodCounts(s)
            for back in 1...180 {
                let day = cal.date(byAdding: .day, value: -back, to: today) ?? today
                let wd = cal.component(.weekday, from: day)
                switch engine.status(s, period: day, today: today, counts: counts) {
                case .met: done[wd] += 1; due[wd] += 1
                case .missed: due[wd] += 1
                default: break
                }
            }
        }
        let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
        let rates: [(Int, Double?)] = order.map { wd in (wd, due[wd] > 0 ? Double(done[wd]) / Double(due[wd]) : nil) }
        let best = rates.compactMap { r in r.1.map { (r.0, $0) } }.max { $0.1 < $1.1 }
        let worst = rates.compactMap { r in r.1.map { (r.0, $0) } }.min { $0.1 < $1.1 }

        return VStack(alignment: .leading, spacing: 20) {
            if pairs.isEmpty {
                Text("Weekdays use daily habits. Add one to see this.").foregroundStyle(Theme.mute)
            } else {
                if let best, let worst, best.0 != worst.0 {
                    Text("Best on \(cal.weekdaySymbols[best.0 - 1]) (\(Int((best.1 * 100).rounded()))%). Weakest on \(cal.weekdaySymbols[worst.0 - 1]) (\(Int((worst.1 * 100).rounded()))%).")
                        .foregroundStyle(Theme.ink)
                }
                ForEach(rates, id: \.0) { wd, rate in
                    HStack(spacing: 14) {
                        Text(cal.weekdaySymbols[wd - 1]).foregroundStyle(Theme.ink).frame(width: 100, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.line)
                                if let rate {
                                    Capsule().fill(wd == best?.0 ? Theme.done : Theme.ink.opacity(0.55))
                                        .frame(width: geo.size.width * rate)
                                }
                            }
                        }
                        .frame(height: 6)
                        Text(rate.map { "\(Int(($0 * 100).rounded()))%" } ?? "–")
                            .foregroundStyle(Theme.mute).frame(width: 44, alignment: .trailing)
                    }
                }
                Text("Based on the last 180 days.").font(.caption).foregroundStyle(Theme.mute)
            }
        }
    }
}
#endif
